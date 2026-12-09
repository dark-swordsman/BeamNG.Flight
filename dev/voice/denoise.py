# Spectral subtraction: noise profile from the quietest 250 ms between 3.4 and 4.4 s.
import sys, wave, numpy as np
src, dst = sys.argv[1], sys.argv[2]
sr = 16000
x = np.fromfile(src, np.int16).astype(float) / 32768
N, H = 1024, 256; win = np.hanning(N)
frames = np.array([x[i:i+N]*win for i in range(0, len(x)-N, H)])
X = np.fft.rfft(frames, axis=1); mag, ph = np.abs(X), np.angle(X)
t = np.arange(len(frames))*H/sr
e = (mag**2).sum(1)
cand = np.where((t > 3.4) & (t < 4.4))[0]; w = int(0.25*sr/H)
best = min(cand[:-w], key=lambda i: e[i:i+w].sum())
print(f"noise window {t[best]:.2f}-{t[best+w]:.2f} s")
noise = mag[best:best+w].mean(0)
gain = np.maximum(1 - 2.0*noise/(mag+1e-12), 0.05)     # over-subtract x2, floor -26 dB
# smooth the gain over time a little to avoid "musical" noise
from numpy.lib.stride_tricks import sliding_window_view as swv
g = np.pad(gain, ((1,1),(0,0)), mode='edge'); gain = (g[:-2]+g[1:-1]+g[2:])/3
Y = np.fft.irfft(mag*gain*np.exp(1j*ph), axis=1)
y = np.zeros(len(x)); norm = np.zeros(len(x))
for k, i in enumerate(range(0, len(x)-N, H)):
    y[i:i+N] += Y[k]*win; norm[i:i+N] += win**2
y /= np.maximum(norm, 1e-6); y /= np.abs(y).max()/0.9
with wave.open(dst, 'wb') as f:
    f.setnchannels(1); f.setsampwidth(2); f.setframerate(sr); f.writeframes((y*32767).astype(np.int16).tobytes())
