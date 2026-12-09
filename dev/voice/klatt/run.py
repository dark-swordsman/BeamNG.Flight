# Render the ATIS items with espeak-ng (atis1) and with the prototype Klatt, both through the game's radio chain.
#   python3 run.py ESPEAK_NATIVE_BUILD [RATE]   (see README.md; output in dev/voice/samples/klatt/, gitignored)
# RATE: words a minute, default 180 (dark, 2026-12-09: 20% faster than the 150 measured from the LAX recording)
import json, os, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(HERE, "..", "samples", "klatt")
os.makedirs(D, exist_ok=True)
FS = 22050
items = [l.strip() for l in open(f"{HERE}/items.txt") if l.strip()]

# espeak-ng's phoneme events (timing) and its own atis1 audio (the pitch track), per item, from pho.c
build = sys.argv[1]
rate = sys.argv[2] if len(sys.argv) > 2 else "180"
data = os.path.join(D, "data")
if not os.path.isdir(data):   # a data folder with our voice added
    os.makedirs(data)
    subprocess.run(["cp", "-r", os.path.join(build, "espeak-ng-data"), os.path.join(data, "espeak-ng-data")], check=True)
    subprocess.run(["cp", os.path.join(HERE, "..", "atis1"), os.path.join(data, "espeak-ng-data", "voices", "!v")], check=True)
for i, text in enumerate(items, 1):
    with open(f"{D}/e{i}.pho", "w") as f:
        subprocess.run([f"{D}/pho", text, f"{D}/e{i}.raw", data, rate], stdout=f, check=True)


def pitch_track(x):
    """f0 every 10 ms by autocorrelation (60-200 Hz); unvoiced filled by interpolation."""
    hop, win = int(FS * 0.01), int(FS * 0.04)
    lo, hi = int(FS / 200), int(FS / 60)
    f0 = []
    rms_all = np.sqrt(np.mean(x ** 2)) + 1e-9
    for s in range(0, len(x), hop):
        w = x[s:s + win]
        if len(w) < win or np.sqrt(np.mean(w ** 2)) < 0.1 * rms_all:
            f0.append(0); continue
        w = w - w.mean()
        ac = np.correlate(w, w, "full")[win - 1:]
        if ac[0] <= 0: f0.append(0); continue
        seg = ac[lo:hi] / ac[0]
        k = int(np.argmax(seg))
        f0.append(FS / (lo + k) if seg[k] > 0.4 else 0)
    f0 = np.array(f0, float)
    v = np.nonzero(f0)[0]
    if len(v) == 0: return [100.0] * len(f0)
    # median-smooth voiced values, then fill gaps
    f0[v] = np.array([np.median(f0[v][max(0, i - 2):i + 3]) for i in range(len(v))])
    return list(np.interp(np.arange(len(f0)), v, f0[v]))


def silence(s): return np.zeros(int(FS * s), np.int16)


ks, es = [], []
for i, text in enumerate(items, 1):
    pho = [l.split() for l in open(f"{D}/e{i}.pho")]
    total = int([p for p in pho if p[0] == "T"][0][1])
    ev = [(int(p[1]), p[2]) for p in pho if p[0] == "P"]
    segs = [{"ph": ph, "start": st, "end": (ev[j + 1][0] if j + 1 < len(ev) else total)} for j, (st, ph) in enumerate(ev)]
    e = np.fromfile(f"{D}/e{i}.raw", np.int16)
    f0 = pitch_track(e.astype(float) / 32768)
    json.dump({"total": total, "segs": segs, "f0": f0}, open(f"{D}/k{i}.json", "w"))
    subprocess.run(["node", f"{HERE}/klatt.mjs", f"{D}/k{i}.json", f"{D}/k{i}.raw"], check=True)
    k = np.fromfile(f"{D}/k{i}.raw", np.int16)
    voiced = [v for v in f0 if v > 0]
    print(f"item {i}: {total / FS:.2f} s, f0 {min(voiced):.0f}-{max(voiced):.0f} Hz")
    ks += [k, silence(0.75)]; es += [e, silence(0.75)]

for name, parts in (("klatt", ks), ("espeak", es)):
    np.concatenate(parts[:-1] + [silence(2)]).tofile(f"{D}/{name}_dry.raw")
    # the clip as made for the game (dev/voice/README.md: 16 kHz, -16 LUFS), then the radio's band and compressor
    # (radio.js: 2 high-passes 280 Hz, 3 low-passes 2700 Hz, Q 0.707; threshold -23 dB, ratio 6, attack 3 ms,
    # release 150 ms) and the faint hiss under a full signal (-40 dB, same band)
    band = "highpass=f=280:p=2,highpass=f=280:p=2,lowpass=f=2700:p=2,lowpass=f=2700:p=2,lowpass=f=2700:p=2"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(FS), "-ac", "1",
                    "-i", f"{D}/{name}_dry.raw",
                    "-f", "lavfi", "-i", f"anoisesrc=color=white:amplitude=0.01:sample_rate=48000",
                    "-filter_complex",
                    f"[0]aresample=16000,loudnorm=I=-16:TP=-1:LRA=11,aresample=48000,{band},"
                    f"acompressor=threshold=-23dB:ratio=6:attack=3:release=150:knee=2[v];"
                    f"[1]{band}[n];[v][n]amix=inputs=2:duration=first:normalize=0,"
                    f"loudnorm=I=-16:TP=-1:LRA=11[o]",
                    "-map", "[o]", "-ar", "48000", f"{D}/{name}_radio.wav"], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(FS), "-ac", "1",
                    "-i", f"{D}/{name}_dry.raw", f"{D}/{name}_dry.wav"], check=True)
print("done")
