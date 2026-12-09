"""Checks the game's synthesizer (lua/ge/extensions/beamngFlight/klatt.lua) against the prototype (klatt.mjs).

    python3 dev/voice/klatt/compare.py

Needs the inputs run.py wrote (dev/voice/samples/klatt/k*.json: espeak-ng's phoneme timing and pitch per item), node
and luajit. For each item: renders it with the prototype and with the Lua port twice (at once, and in 1 ms steps as in
game), and compares them sample for sample. The two Lua renders must be identical (stopping and going on changes
nothing); against the prototype only rounding may differ (the 16-bit output by a step or two). Also prints the Lua
render's cost per second of speech. Writes lua_dry.raw / lua_dry.wav next to the inputs to listen to.
"""
import glob, json, os, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
D = os.path.join(HERE, "..", "samples", "klatt")
FS = 22050


def lua_literal(v):
    if isinstance(v, dict):
        return "{" + ",".join(f"[{json.dumps(k)}]={lua_literal(x)}" for k, x in v.items()) + "}"
    if isinstance(v, list):
        return "{" + ",".join(lua_literal(x) for x in v) + "}"
    if isinstance(v, str):
        return json.dumps(v)   # (phoneme names: plain ASCII, so JSON's quoting is valid Lua)
    return repr(float(v)) if isinstance(v, float) else str(v)


inputs = sorted(glob.glob(os.path.join(D, "k*.json")), key=lambda p: int(os.path.basename(p)[1:-5]))
if not inputs:
    sys.exit("no inputs: run run.py first (README.md)")
ok, parts, total_s, total_cpu = True, [], 0.0, 0.0
for p in inputs:
    name = os.path.basename(p)[:-5]
    inp = json.load(open(p))
    lua_in = os.path.join(D, name + ".lua")
    open(lua_in, "w").write("return " + lua_literal(inp) + "\n")
    js_raw, l1, l2 = (os.path.join(D, f"{name}{s}.raw") for s in ("", "_lua", "_lua_sliced"))
    subprocess.run(["node", os.path.join(HERE, "klatt.mjs"), p, js_raw], check=True)
    cpu, _ = subprocess.run(["luajit", os.path.join(HERE, "render.lua"), REPO, lua_in, l1],
                            check=True, capture_output=True, text=True).stdout.split()
    _, steps = subprocess.run(["luajit", os.path.join(HERE, "render.lua"), REPO, lua_in, l2, "0.001"],
                              check=True, capture_output=True, text=True).stdout.split()
    a, b, c = (np.fromfile(f, np.int16).astype(int) for f in (js_raw, l1, l2))
    dur = inp["total"] / FS
    total_s += dur; total_cpu += float(cpu)
    diff = int(np.max(np.abs(a - b))) if len(a) == len(b) else None
    same_sliced = len(b) == len(c) and bool(np.all(b == c))
    good = diff is not None and diff <= 2 and same_sliced
    ok = ok and good
    print(f"{name}: {dur:.2f} s, max diff vs prototype {diff}, sliced ({steps} steps) identical: {same_sliced}, "
          f"lua {float(cpu) * 1000:.1f} ms ({float(cpu) / dur * 1000:.1f} ms per s of speech) {'ok' if good else 'FAIL'}")
    parts += [b.astype(np.int16), np.zeros(int(FS * 0.75), np.int16)]
print(f"all: {total_s:.1f} s of speech in {total_cpu * 1000:.0f} ms of luajit ({total_cpu / total_s * 1000:.1f} ms per s)")
np.concatenate(parts).tofile(os.path.join(D, "lua_dry.raw"))
subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(FS), "-ac", "1",
                "-i", os.path.join(D, "lua_dry.raw"), os.path.join(D, "lua_dry.wav")], check=True)
sys.exit(0 if ok else 1)
