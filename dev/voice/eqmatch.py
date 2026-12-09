# EQ-match: shape src's long-term spectrum to ref's (speech frames only), 1/3-octave smoothed, 250-2800 Hz.
import sys, wave, numpy as np
sr = 16000
def load(p): return np.fromfile(p, np.int16).astype(float)/32768
ref, src = load(sys.argv[1]), load(sys.argv[2]); dst = sys.argv[3]
N = 2048; win = np.hanning(N); fq = np.fft.rfftfreq(N, 1/sr)
def ltas(x):
    fr = [x[i:i+N]*win for i in range(0, len(x)-N, N//4)]
    e = np.array([(f*f).mean() for f in fr]); keep = e > 0.1*np.percentile(e, 90)
    return np.mean([np.abs(np.fft.rfft(f))**2 for f, k in zip(fr, keep) if k], axis=0)
R, X = ltas(ref), ltas(src)
def smooth(P):  # 1/3 octave
    out = np.empty_like(P)
    for i, f in enumerate(fq):
        lo, hi = f/2**(1/6), f*2**(1/6); m = (fq >= lo) & (fq <= hi)
        out[i] = P[m].mean() if m.any() else P[i]
    return out
Rs, Xs = smooth(R), smooth(X)
gdb = 10*np.log10(Rs/Xs); band = (fq >= 250) & (fq <= 2800)
gdb -= np.median(gdb[band]); gdb = np.clip(gdb, -18, 18); gdb[~band] = np.interp(fq[~band], fq[band], gdb[band])
for f in (300, 400, 500, 700, 1000, 1400, 2000, 2500):
    print(f"{f:5d} Hz: {gdb[np.argmin(abs(fq-f))]:+5.1f} dB")
g = 10**(gdb/20)
# apply with overlap-add
H = N//4; y = np.zeros(len(src)+N); norm = np.zeros(len(src)+N)
xp = np.concatenate([src, np.zeros(N)])
for i in range(0, len(src), H):
    f = xp[i:i+N]*win; Y = np.fft.irfft(np.fft.rfft(f)*g)
    y[i:i+N] += Y*win; norm[i:i+N] += win**2
y = y[:len(src)]/np.maximum(norm[:len(src)], 1e-6); y /= np.abs(y).max()/0.9
with wave.open(dst, 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr); w.writeframes((y*32767).astype(np.int16).tobytes())
