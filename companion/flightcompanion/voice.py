"""Voice out (#155, docs/feature-specs/network.md "Voice"): this player's microphone to the Flight server while they
push to talk.

How it works, in plain words: the game says when push to talk starts and on which frequency ({"t": "voiceTx",
"khz": 118005}) and when it ends ({"t": "voiceTx", "khz": null}). While it's held, this service's own thread opens the
microphone (mic.py), reads it 20 ms at a time, encodes each block in mu-law and sends it straight to the server as a
voice frame (the layout: server/voice.go) through the network service's socket: the sound never goes through the game.
Released, the microphone is closed (it's open only while transmitting, as a real radio's). Voice from others comes
in through the network service (network.py, "netVoice" to the game).

The microphone failing to open is reported to the game ({"t": "voiceStatus", "state": "error", "reason"}) and tried
again at the next push; "ok" once it opens.
"""

import struct
import threading
import time

from .common import log
from .mic import BLOCK_S, Mic, MicError, ulaw_encode
from .service import Service

RATE = 8000
CODEC_ULAW = 1
HEADER = struct.Struct(">cBHII")   # 'V', codec, sequence, kHz, talker id (0: the server fills it in)


class VoiceService(Service):
    name = "voice"

    def __init__(self, network):
        super().__init__()
        self.network = network
        self.khz = None          # the frequency push to talk is held on, None when not
        self.seq = 0
        self.status = None
        self.wake = threading.Event()
        self.run_guarded(self.work)

    def connected(self, link):
        super().connected(link)
        self.khz = None          # (a new game hasn't pushed yet)
        if self.status:
            self.send(self.status)

    def on_message(self, msg):
        if msg.get("t") != "voiceTx":
            return
        khz = msg.get("khz")
        self.khz = round(khz) if isinstance(khz, (int, float)) and khz > 0 else None
        self.wake.set()

    def set_status(self, state, reason=None):
        st = {"t": "voiceStatus", "state": state, "reason": reason}
        if st != self.status:
            self.status = st
            self.report("E" if state == "error" else "I", f"voice: {state}" + (f" ({reason})" if reason else ""))
            self.send(st)

    def work(self):
        while True:   # (each pass waits for a push, then talks until it's released)
            self.wake.wait(1)
            self.wake.clear()
            if self.khz is None:
                continue
            try:
                mic = Mic(RATE)
            except MicError as e:
                self.set_status("error", str(e))
                while self.khz is not None:   # (until released: retried at the next push; each pass waits)
                    self.wake.wait(1)
                    self.wake.clear()
                continue
            self.set_status("ok")
            opened = time.monotonic()
            frames, latency = 0, None
            try:
                while True:   # (each pass waits for the next 20 ms of sound)
                    khz = self.khz
                    if khz is None:
                        break
                    sound = ulaw_encode(mic.read())
                    self.seq = (self.seq + 1) & 0xFFFF
                    self.network.send_bytes(HEADER.pack(b"V", CODEC_ULAW, self.seq, khz, 0) + sound)
                    frames += 1
                latency = mic.latency_s()   # (at the end: right after opening, nothing is buffered yet)
            except MicError as e:
                self.set_status("error", str(e))
            finally:
                mic.close()
            log("I", f"voice: sent {frames} frames ({time.monotonic() - opened:.1f} s)"
                     + (f", microphone latency {latency * 1000:.0f} ms" if latency is not None else ""))
