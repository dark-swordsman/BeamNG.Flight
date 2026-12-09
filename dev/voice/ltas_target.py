import sys, numpy as np
sr=16000; x=np.fromfile(sys.argv[1],np.int16).astype(float)/32768
N=2048; win=np.hanning(N); H=N//4
fr=np.array([x[i:i+N]*win for i in range(0,len(x)-N,H)]); P=np.abs(np.fft.rfft(fr,axis=1))**2
t=np.arange(len(fr))*H/sr; e=P.sum(1)
noise=P[(t>3.68)&(t<3.80)].mean(0)
speech=P[e>3*noise.sum()].mean(0)
clean=np.maximum(speech-noise, 0.05*speech)
np.save(sys.argv[2], clean)
fq=np.fft.rfftfreq(N,1/sr); d=10*np.log10(clean); d-=d[(fq>900)&(fq<1100)].mean()
print('target (dB vs 1 kHz):', ' '.join(f'{f}:{d[np.argmin(abs(fq-f))]:+.0f}' for f in (200,300,400,500,700,1000,1400,2000,2500,2700,3000)))
