"""Writes the seven test ATIS items (espeak-ng's phoneme timing and pitch from run.py, dev/voice/samples/klatt/k*.json)
as game data for the speech engine to say until its own front end exists (#95):
lua/ge/extensions/beamngFlight/data/speech_test.lua.

    python3 dev/voice/klatt/export_test.py
"""
import glob, json, os

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
D = os.path.join(HERE, "..", "samples", "klatt")
OUT = os.path.join(REPO, "lua", "ge", "extensions", "beamngFlight", "data", "speech_test.lua")

items = sorted(glob.glob(os.path.join(D, "k*.json")), key=lambda p: int(os.path.basename(p)[1:-5]))
texts = [l.strip() for l in open(os.path.join(HERE, "items.txt")) if l.strip()]
lines = ["-- The test ATIS (#95), made by dev/voice/klatt/export_test.py: espeak-ng's phonemes, their timing (samples at",
         "-- 22050 Hz) and the pitch every 10 ms, per item. Said by the speech engine until its own front end exists.",
         "return {"]
for p, text in zip(items, texts):
    k = json.load(open(p))
    segs = ",".join("{ph=%s,start=%d,['end']=%d}" % (json.dumps(s["ph"]), s["start"], s["end"]) for s in k["segs"])
    f0 = ",".join("%.1f" % v for v in k["f0"])
    lines.append("  { text = %s, total = %d,\n    segs = {%s},\n    f0 = {%s} }," % (json.dumps(text), k["total"], segs, f0))
lines.append("}")
open(OUT, "w").write("\n".join(lines) + "\n")
print(f"{len(items)} items -> {os.path.relpath(OUT, REPO)} ({os.path.getsize(OUT)} bytes)")
