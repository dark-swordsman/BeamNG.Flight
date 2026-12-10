#!/usr/bin/env python3
"""The game's air, measured (development only, #126): holds the player's vehicle still (gravity 0), teleports it
through a range of heights and reads what the vehicle VM reports there (density, relative density, pressure,
temperature, getAltitude), as CSV on stdout. Then puts the vehicle back where it was and restores gravity.

  python3 dev/airsweep.py [FROM TO STEP]      default 100 13000 100 (metres of world z)
  python3 dev/airsweep.py --check            a few heights against the model in docs/game-air.md: run it after a
                                             BeamNG update to see whether the air changed (or got fixed)

Uses dev/remote.py, so the game must be running with the dev mod. Moves the vehicle: not during a flight. Its
sea-level temperature is the map's (core_environment); docs/game-air.md has what the numbers mean.
"""
import math
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SETTLE_S = 0.15  # after a teleport, before reading (a few game frames)

READ = ('local p=obj:getPosition(); return string.format("%.3f,%.3f,%.6f,%.6f,%.2f,%.4f", p.z, obj:getAltitude(), '
        'obj:getAirDensity(), obj:getRelativeAirDensity(), obj:getEnvPressure(), obj:getEnvTemperature())')


def rem(kind, code):
    r = subprocess.run([sys.executable, os.path.join(HERE, 'remote.py'), kind, code],
                       capture_output=True, text=True, timeout=10)
    out = (r.stdout + r.stderr).strip()
    if r.returncode:
        sys.exit(f'remote: {out}')
    return out


def teleport(z, x='p.x', y='p.y', rot='quat(v:getRotation())'):
    rem('lua', f'local v=getPlayerVehicle(0); local p=v:getPosition(); local r={rot}; '
               f'v:setPositionRotation({x},{y},{z},r.x,r.y,r.z,r.w)')


def model(z, t0):
    """docs/game-air.md: density and pressure halve every 18.075 / 20.629 m per kelvin of sea-level temperature,
    straight lines between the halvings; temperature falls 6.5 K/km with no tropopause."""
    def halving(x):
        i = math.floor(x)
        return 2 ** i * (1 + x - i)
    return 1.225 * halving(-z / (18.075 * t0)), 101325 * halving(-z / (20.629 * t0)), t0 - 0.0065 * z


def sweep(heights):
    start = rem('lua', 'local v=getPlayerVehicle(0); local p=v:getPosition(); local r=quat(v:getRotation()); '
                       'return string.format("%f %f %f %f %f %f %f", p.x, p.y, p.z, r.x, r.y, r.z, r.w)').split()
    if len(start) != 7:
        sys.exit(f'no vehicle: {" ".join(start)}')
    t0 = float(rem('lua', 'return core_environment.getTemperatureK()'))
    rem('vlua', 'obj:setGravity(0)')
    rows = []
    try:
        for z in heights:
            teleport(z)
            time.sleep(SETTLE_S)
            rows.append([float(v) for v in rem('vlua', READ).split(',')])
    finally:
        x, y, z, qx, qy, qz, qw = start
        rem('lua', f'local v=getPlayerVehicle(0); v:setPositionRotation({x},{y},{float(z) + 0.3},{qx},{qy},{qz},{qw}); '
                   'core_environment.setGravity(core_environment.getGravity())')
    return t0, rows


def main():
    a = sys.argv[1:]
    if a == ['--check']:
        t0, rows = sweep([500, 3000, 6000, 9781, 12000])
        worst = 0
        print(f'sea level {t0:.2f} K')
        for z, _, rho, _, p, T in rows:
            mr, mp, mT = model(z, t0)
            err = max(abs(rho / mr - 1), abs(p / mp - 1), abs(T - mT) / mT)
            worst = max(worst, err)
            print(f'z {z:7.1f}  rho {rho:.5f} (model {mr:.5f})  p {p:9.1f} ({mp:9.1f})  T {T:.2f} ({mT:.2f})')
        print('matches the model (docs/game-air.md)' if worst < 1e-3 else
              f'DIFFERS from the model by up to {worst:.1%}: the air changed, see docs/game-air.md')
        return
    lo, hi, step = (float(v) for v in a) if len(a) == 3 else (100.0, 13000.0, 100.0)
    if step <= 0 or hi < lo or (hi - lo) / step > 2000:
        sys.exit(__doc__)
    t0, rows = sweep([lo + i * step for i in range(int((hi - lo) / step + 1e-6) + 1)])
    print(f'# sea level {t0:.2f} K')
    print('z,altitude,rho,rel,p,T')
    for r in rows:
        print(','.join(f'{v:g}' for v in r))


if __name__ == '__main__':
    main()
