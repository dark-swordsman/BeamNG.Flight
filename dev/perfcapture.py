#!/usr/bin/env python3
"""Capture our frame times for a while (development only): polls the dev page's frame chart data
(beamngFlightDev_web, http://127.0.0.1:51918/frames.json, frametime.lua) and samples the engine's phases
(Engine.Debug.getLastPerformanceMetrics, through dev/remote.py), then prints the frame rate, frame time percentiles,
our parts' mean / max and the frames over 50 ms with the parts that ran in them. docs/TESTING.md "Performance".

  python3 dev/perfcapture.py [seconds]      default 60
"""
import json, time, urllib.request, subprocess, sys, statistics as st
U='http://127.0.0.1:51918/frames.json?since=%d'
since=0; names=None; frames={}
eng=[]
SECONDS=float(sys.argv[1]) if len(sys.argv)>1 else 60
t_end=time.time()+SECONDS
first=json.load(urllib.request.urlopen(U%0,timeout=3))
since=max(f[0] for f in first['frames'])  # start fresh
names=first['names']
nexteng=0
while time.time()<t_end:
    d=json.load(urllib.request.urlopen(U%since,timeout=3))
    for f in d['frames']:
        frames[f[0]]=f
    if d['frames']: since=max(f[0] for f in d['frames'])
    if time.time()>nexteng:
        r=subprocess.run(['python3','dev/remote.py','lua',"local t={} Engine.Debug.getLastPerformanceMetrics(t) local o={} for k,v in pairs(t) do if type(v)=='number' then o[#o+1]=k..'='..string.format('%.2f',v) end end return table.concat(o,' ')"],capture_output=True,text=True,timeout=5)
        eng.append(r.stdout.strip()); nexteng=time.time()+3
    time.sleep(0.5)
F=[frames[k] for k in sorted(frames)]
n=len(F); ft=[f[1] for f in F]
ours=[sum(f[2:]) for f in F]
q=lambda a,p: sorted(a)[min(len(a)-1,int(p*len(a)))]
print(f'frames {n} over {SECONDS:g} s = {n/SECONDS:.1f} fps (frame numbers {F[0][0]}..{F[-1][0]}, missing {F[-1][0]-F[0][0]+1-n})')
print(f'frame ms: mean {st.mean(ft):.1f} p50 {q(ft,.5):.1f} p95 {q(ft,.95):.1f} p99 {q(ft,.99):.1f} max {max(ft):.1f}')
print(f'ours ms:  mean {st.mean(ours):.2f} p95 {q(ours,.95):.2f} max {max(ours):.2f}')
print('per part (mean / max ms):')
for i,nm in enumerate(names):
    v=[f[2+i] for f in F]
    if max(v)>0.05: print(f'  {nm:24s} {st.mean(v):6.3f} {max(v):7.2f}')
big=[f for f in F if f[1]>50]
print(f'frames over 50 ms: {len(big)}')
for f in big[:15]:
    parts=sorted(((f[2+i],names[i]) for i in range(len(names))),reverse=True)[:2]
    print(f'  #{f[0]} {f[1]:.0f} ms, ours {sum(f[2:]):.1f}: '+', '.join(f'{n} {v:.1f}' for v,n in parts))
print('engine samples:'); [print('  ',e[:400]) for e in eng[:4]]
