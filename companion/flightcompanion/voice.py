"""Voice out (#155, docs/feature-specs/network.md "Voice"): this player's microphone to the Flight server while they
push to talk.

How it works, in plain words: the game says when push to talk starts and on which frequency ({"t": "voiceTx",
"khz": 118005}) and when it ends ({"t": "voiceTx", "khz": null}). While it's held, this service's own thread opens the
microphone (mic.py), reads it 20 ms at a time, encodes each block in mu-law and sends it straight to the server as a
voice frame (the layout: server/voice.go) through the network service's socket: the sound never goes through the game.
Released, the microphone is closed (it's open only while transmitting, as a real radio's). Voice from others comes
in through the network service (network.py, "netVoice" to the game).

Mic level: microphones differ widely (one tested at 5% of full scale), so by default an automatic gain levels the
voice before encoding, as many radios' mic AGC does (class Gain): it follows the voice's peak level (rising at once,
falling slowly) and sets the gain that brings it to TARGET, capped at MAX_GAIN so silence isn't raised to a roar;
the gain rises gliding across a block (no clicks) and drops at once (no clipping). The game can turn it off ("autoGain": false) and give the gain by
hand ("gainDb"); both settings arrive with each push (micAutoGain / micGainDb, docs/SETTINGS.md).

The microphone failing to open is reported to the game ({"t": "voiceStatus", "state": "error", "reason"}) and tried
again at the next push; "ok" once it opens.
"""

import array
import struct
import threading
import time

from .common import log
from .mic import BLOCK_S, Mic, MicError, ulaw_encode
from .service import Service

RATE = 8000
CODEC_ULAW = 1
HEADER = struct.Struct(">cBHII")   # 'V', codec, sequence, kHz, talker id (0: the server fills it in)
TARGET = 16000                     # automatic gain: the voice's peaks brought to this (half of full scale)
MAX_GAIN = 20                      # and raised at most this much (26 dB)
RELEASE = 0.97                     # the followed peak falls by this each 20 ms block (to a third in a second)


class Gain:
    """A block of 16-bit samples made louder or quieter: automatic (auto) or by a fixed gain."""

    def __init__(self):
        self.peak = TARGET / 4     # (kept from one push to the next: the first words start at the last level)
        self.gain = 1.0

    def apply(self, pcm, auto=True, fixed=1.0):
        a = array.array("h", pcm)
        if auto:
            self.peak = max(max(map(abs, a), default=0), self.peak * RELEASE)
            want = min(MAX_GAIN, TARGET / max(self.peak, 1))
        else:
            want = fixed
        g0, n = (self.gain if want > self.gain else want), len(a)   # (down at once: a sudden shout doesn't clip)
        if g0 == want == 1.0:
            return pcm
        step = (want - g0) / max(n, 1)
        for i in range(n):
            v = int(a[i] * (g0 + step * i))
            a[i] = 32767 if v > 32767 else -32767 if v < -32767 else v
        self.gain = want
        return a.tobytes()


class VoiceService(Service):
    name = "voice"

    def __init__(self, network):
        super().__init__()
        self.network = network
        self.khz = None          # the frequency push to talk is held on, None when not
        self.seq = 0
        self.status = None
        self.auto_gain, self.gain_db = True, 0.0
        self.gain = Gain()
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
        self.auto_gain = msg.get("autoGain") is not False
        db = msg.get("gainDb")
        self.gain_db = max(-20.0, min(40.0, float(db))) if isinstance(db, (int, float)) else 0.0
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
                    pcm = self.gain.apply(mic.read(), self.auto_gain, 10 ** (self.gain_db / 20))
                    sound = ulaw_encode(pcm)
                    self.seq = (self.seq + 1) & 0xFFFF
                    self.network.send_bytes(HEADER.pack(b"V", CODEC_ULAW, self.seq, khz, 0) + sound)
                    frames += 1
                latency = mic.latency_s()   # (at the end: right after opening, nothing is buffered yet)
            except MicError as e:
                self.set_status("error", str(e))
            finally:
                mic.close()
            log("I", f"voice: sent {frames} frames ({time.monotonic() - opened:.1f} s), gain x{self.gain.gain:.1f}"
                     + (f", microphone latency {latency * 1000:.0f} ms" if latency is not None else ""))
