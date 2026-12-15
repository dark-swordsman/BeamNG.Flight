#!/usr/bin/env python3
"""A headless player who talks on the flight network (development only, #155): tests voice without a second machine.

It joins a Flight server as a player (the companion's own network code, fed by a fake game link), stands near the
running game's plane on its COM 1 frequency, and transmits a sound as voice frames, as a companion does while push
to talk is held: a WAV file, a test tone, or this machine's microphone.

  python3 dev/talker.py [--server host[:port]] [--wav file.wav | --tone | --mic | --record] [--seconds 5] [--talks 1]
                        [--gap 2] [--khz 118005] [--north 1] [--agl 300] [--name talker] [--listen S]

- Where and which frequency: from the game through dev/remote.py (its plane's position and COM 1), unless --khz /
  --lat / --lon are given. --north NM puts the talker that far north of the plane, --agl m above the ground there
  (the plane's altitude stands in for the ground: start it with the plane on the ground).
- What it sends: --wav (any rate, mono or stereo, 16-bit; resampled to 8 kHz), --tone (a 1 kHz beep, half a second on
  and off), --mic (the default input, the companion's mic.py), --record (first --seconds from the mic, with a bell
  to start, then sent: hear your own voice as others will). The mic's sound goes through the companion's automatic
  gain (voice.py Gain) unless --gain-db is given. --talks N transmissions of --seconds each, --gap s
  apart.
- It prints what the server said and, at the end, the voice it heard from others (as a listener it's tuned there too).
  --listen S: send nothing, stay S seconds as a listener, then print the frames heard, lost (sequence gaps) and how
  unevenly they came (the spread of their arrival times against a steady 20 ms).
"""
import argparse
import array
import json
import math
import os
import subprocess
import sys
import time
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "companion"))

from flightcompanion.mic import BLOCK_S, Mic, ulaw_encode            # noqa: E402
from flightcompanion.network import NetworkService                   # noqa: E402
from flightcompanion.voice import CODEC_ULAW, HEADER, RATE, Gain     # noqa: E402

FRAME = int(RATE * BLOCK_S)
NM_DEG = 1 / 60   # degrees of latitude in a nautical mile


class FakeLink:
    def __init__(self):
        self.msgs = []

    def send(self, msg):
        msg = {**msg, "_at": time.monotonic()}   # (a copy: the service compares the status it sent with the next)
        self.msgs.append(msg)
        if msg.get("t") in ("netStatus", "netGone") or (msg.get("t") == "netPeer" and len(self.msgs) < 50):
            print("<-", json.dumps({k: v for k, v in msg.items() if k not in ("d", "_at")}))
        return True

    def log(self, level, msg):
        print(level, msg)


def game_lua(code):
    out = subprocess.run([sys.executable, os.path.join(HERE, "remote.py"), "lua", code], capture_output=True,
                         text=True, timeout=10)
    return json.loads(out.stdout) if out.returncode == 0 and out.stdout.strip() else None


def wav_frames(path):
    with wave.open(path) as w:
        n, rate, ch, width = w.getnframes(), w.getframerate(), w.getnchannels(), w.getsampwidth()
        if width != 2:
            sys.exit(f"{path}: 16-bit WAV only")
        raw = array.array("h", w.readframes(n))
    mono = raw[::ch] if ch > 1 else raw
    out = array.array("h", (mono[min(len(mono) - 1, int(i * rate / RATE))] for i in range(int(len(mono) * RATE / rate))))
    return [out[i:i + FRAME].tobytes().ljust(FRAME * 2, b"\0") for i in range(0, len(out), FRAME)]


def tone_frames(seconds):
    out = []
    for f in range(int(seconds / BLOCK_S)):
        on = (f * BLOCK_S) % 1 < 0.5
        out.append(array.array("h", (int(on * 8000 * math.sin(2 * math.pi * 1000 * (f * FRAME + i) / RATE))
                                     for i in range(FRAME))).tobytes())
    return out


def listen_report(frames):
    """Frames heard, lost, and arrival jitter per talk (a gap over 0.3 s starts a new one)."""
    print(f"voice heard: {len(frames)} frames")
    talks, cur = [], []
    for f in frames:
        if cur and f["_at"] - cur[-1]["_at"] > 0.3:
            talks.append(cur)
            cur = []
        cur.append(f)
    if cur:
        talks.append(cur)
    for n, t in enumerate(talks, 1):
        lost = sum(((b["seq"] - a["seq"]) & 0xFFFF) - 1 for a, b in zip(t, t[1:]))
        # arrival against a steady clock from the first frame, by sequence: how late each came
        late = sorted(f["_at"] - t[0]["_at"] - ((f["seq"] - t[0]["seq"]) & 0xFFFF) * BLOCK_S for f in t)
        spread = (late[-1] - late[0]) * 1000
        print(f"talk {n}: {len(t)} frames, {lost} lost, {t[-1]['_at'] - t[0]['_at']:.2f} s, from talker "
              f"{t[0]['id']}, arrival spread {spread:.1f} ms (p95 {(late[int(len(late) * .95)] - late[0]) * 1000:.1f})")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--server", default="127.0.0.1")
    ap.add_argument("--name", default="talker")
    src = ap.add_mutually_exclusive_group()
    src.add_argument("--wav")
    src.add_argument("--tone", action="store_true")
    src.add_argument("--mic", action="store_true")
    src.add_argument("--record", action="store_true")
    ap.add_argument("--gain-db", type=float)
    ap.add_argument("--seconds", type=float, default=5)
    ap.add_argument("--talks", type=int, default=1)
    ap.add_argument("--gap", type=float, default=2)
    ap.add_argument("--khz", type=float)
    ap.add_argument("--lat", type=float)
    ap.add_argument("--lon", type=float)
    ap.add_argument("--north", type=float, default=1)
    ap.add_argument("--agl", type=float, default=300)
    ap.add_argument("--listen", type=float)
    args = ap.parse_args()

    lat, lon, ground, khz = args.lat, args.lon, 0.0, args.khz
    if lat is None or khz is None:
        g = game_lua('local p = beamngEarth_api and beamngEarth_api.pose(); local f = beamngFlight_core and '
                     'package.loaded["beamngFlight/radio"].netState(); return { lat = p and p.lat, lon = p and p.lon, '
                     'alt = p and p.alt, com = f and f.com }') or {}
        if lat is None and g.get("lat") is not None:
            lat, lon = g["lat"] + args.north * NM_DEG, g["lon"]
            ground = g.get("alt") or 0   # (the plane's altitude stands in for the ground: a plane on the ground)
        if khz is None and g.get("com"):
            khz = g["com"][0]
    if lat is None or khz is None:
        sys.exit("no position or frequency from the game: give --lat --lon --khz")
    khz = round(khz)
    pos = {"lat": lat, "lon": lon, "alt": ground + args.agl, "agl": args.agl}
    print(f"talker at {lat:.5f}, {lon:.5f}, {pos['alt']:.0f} m, on {khz / 1000:.3f}")

    link, net = FakeLink(), NetworkService()
    net.connected(link)
    net.on_message({"t": "netServer", "addr": args.server})

    def state(tx):
        net.on_message({"t": "netState", "name": args.name, "s": {"com": [khz], "tx": khz if tx else None, **pos}})

    for _ in range(30):   # (up to 3 s for the server's first answer)
        state(False)
        time.sleep(0.1)
        if net.heard:
            break
    if not net.heard:
        sys.exit("no answer from the server")

    if args.listen:
        end = time.monotonic() + args.listen
        while time.monotonic() < end:   # (a state a second, as a game sends)
            state(False)
            time.sleep(min(1, max(0, end - time.monotonic())))
        listen_report([m for m in link.msgs if m.get("t") == "netVoice"])
        net.on_message({"t": "netServer", "addr": ""})
        time.sleep(0.1)
        return
    gain = Gain()
    level = (lambda pcm: gain.apply(pcm, args.gain_db is None, 10 ** ((args.gain_db or 0) / 20)))
    mic = Mic(RATE) if args.mic else None
    if args.record:
        subprocess.run(["paplay", "/usr/share/sounds/freedesktop/stereo/bell.oga"], capture_output=True)
        rec = Mic(RATE)
        frames = [level(rec.read()) for _ in range(int(args.seconds / BLOCK_S))]
        rec.close()
        print(f"recorded {args.seconds} s, gain x{gain.gain:.1f}")
    else:
        frames = None if mic else (wav_frames(args.wav) if args.wav else tone_frames(args.seconds))
    seq, last_state = 0, 0
    for talk in range(args.talks):
        state(True)
        start = time.monotonic()
        n = int(args.seconds / BLOCK_S)
        for i in range(n):   # (each pass waits until its frame's time, 20 ms apart)
            pcm = level(mic.read()) if mic else frames[i % len(frames)]
            seq = (seq + 1) & 0xFFFF
            net.send_bytes(HEADER.pack(b"V", CODEC_ULAW, seq, khz, 0) + ulaw_encode(pcm))
            if time.monotonic() - last_state > 1:
                state(True)
                last_state = time.monotonic()
            if not mic:
                time.sleep(max(0, start + (i + 1) * BLOCK_S - time.monotonic()))
        state(False)
        print(f"talk {talk + 1}: {n} frames in {time.monotonic() - start:.2f} s")
        end = time.monotonic() + (args.gap if talk + 1 < args.talks else 1)
        while time.monotonic() < end:   # (keep the state going between talks)
            state(False)
            time.sleep(min(1, max(0, end - time.monotonic())))
    if mic:
        mic.close()
    heard = [m for m in link.msgs if m.get("t") == "netVoice"]
    print(f"voice heard from others: {len(heard)} frames")
    net.on_message({"t": "netServer", "addr": ""})   # (says bye)
    time.sleep(0.1)


if __name__ == "__main__":
    main()
