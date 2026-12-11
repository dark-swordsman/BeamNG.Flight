#!/usr/bin/env python3
"""Co-pilot helpers for an agent flying along with dark (development only, #143). Reads the debug server's
/state.json (its fields are SI: m, m/s) and asks the game through dev/remote.py; prints aviation units (ft, kt, fpm,
NM). An agent runs these on a timer (status every 2 min, atis every few) or on request (descent).

  python3 dev/copilot.py status
      one line: altitude, IAS, ground speed, vertical speed, next fix and distance, cross-track, the autopilot's modes,
      selected altitude (ap.alt: ap.altHold is the last ALT hold and goes stale in VS) and its message; also appended
      to <user folder>/beamng_flight_dev/copilot.log.
  python3 dev/copilot.py atis [--dest ICAO] [--range NM]
      tunes COM 1's active frequency to the nearest ATIS in the COM band (118-136.99 MHz: some listed ATIS are
      military frequencies a COM can't tune), or to the destination's (default: the plan's last airport) once within
      --range NM (default 60, an ATIS's service volume, AIM 4-1-13). Says what it tuned and the signal there.
  python3 dev/copilot.py descent --to FIX --at FT [--ias KT] [--vs FPM]
      a constant-VS descent to cross FIX (a waypoint of the active plan) at FT: the VS needed if starting now, and
      for a few VS (or --vs) how far before FIX to start and the altitude at each fix on the way. At the current IAS
      unless --ias (held through the descent). Distances are along the plan.

The descent model: constant IAS; true airspeed from the game's air (the measured IAS / TAS ratio at the plane's
height, blended to the standard atmosphere at sea level, since the game's air is thinner than standard aloft:
docs/game-air.md); the wind as the current ground speed minus TAS, held. No deceleration segment: a jet at idle on
about a 3 degree path holds its speed (flight 7), so plan the slowdown yourself (about 10 NM level).
"""
import argparse
import json
import math
import os
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remote  # noqa: E402

KT, FT, FPM, NM = 1.943844, 0.3048, 196.8504, 1852.0
STATE_URL = 'http://127.0.0.1:51918/state.json'
COM_MIN, COM_MAX = 118000, 136990          # kHz, as radio.lua
ATIS_TYPES = ('ATIS', 'D-ATIS')            # OurAirports' types; 'ATIS DEP' left out (departures)
MAX_STEPS = 200000                         # integration steps (1 s each) before giving up


def state():
    try:
        return json.load(urllib.request.urlopen(STATE_URL, timeout=5))['state']
    except (OSError, ValueError) as e:
        sys.exit('no state from the debug server (game running with beamng_flight_dev?): ' + str(e))


def lua(code):
    """GE Lua through the remote; the result parsed as JSON when it is"""
    try:
        ok, text = remote.send('lua', code)
    except OSError as e:
        sys.exit('no answer from the game: ' + str(e))
    if not ok:
        sys.exit('game Lua failed: ' + str(text))
    try:
        return json.loads(text)
    except (TypeError, ValueError):
        return text


def dist_nm(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    a = math.sin((p2 - p1) / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(math.radians(lon2 - lon1) / 2) ** 2
    return 3440.065 * 2 * math.asin(math.sqrt(min(1.0, a)))


# --- status -------------------------------------------------------------------------------------------------------

def status(_args):
    d = state()
    f, nav, ap = d['fields'], d.get('nav') or {}, d.get('ap') or {}
    bad = [f"{s.get('id')}: {s.get('state')} ({s.get('reason')})" for s in d.get('sources', [])
           if s.get('state') not in ('ok', 'active', None)]
    armed = f" armed {ap['vertArmed']}" if ap.get('vertArmed') else ''
    line = (f"{time.strftime('%H:%M:%S')} alt {f['alt'] / FT:.0f} ft  IAS {f['ias'] * KT:.0f} kt  "
            f"GS {f['gs'] * KT:.0f} kt  VS {f['vs'] * FPM:+.0f} fpm  to {nav.get('toName')} "
            f"{(nav.get('dis') or 0) / NM:.1f} NM  xtk {nav.get('xtk') or 0:.0f} m | "
            f"AP {'on' if ap.get('engaged') else 'OFF'} {ap.get('lat')}/{ap.get('vert')}{armed} "
            f"sel {(ap.get('alt') or 0) / FT:.0f} ft  vs {(ap.get('vs') or 0) * FPM:+.0f}  "
            f"spd {(ap.get('spd') or 0) * KT:.0f} | {ap.get('msg')}"
            + (' | ' + '; '.join(bad) if bad else ''))
    print(line)
    folder = lua('return FS:getUserPath()')
    if isinstance(folder, str):
        path = os.path.join(folder, 'beamng_flight_dev', 'copilot.log')
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'a') as fh:
            fh.write(line + '\n')


# --- atis ---------------------------------------------------------------------------------------------------------

ATIS_LUA = r'''
local ap = package.loaded['beamngFlight/airports']
local radio = package.loaded['beamngFlight/radio']
if not ap or not ap.freqs then return { err = 'airports not loaded' } end
local geo = require('beamngFlight/geo')
local lat, lon, altM, dest, range = %(lat)r, %(lon)r, %(alt)r, %(dest)s, %(range)r
local types = { %(types)s }
local fa, ft, fk = ap.freqs()
local best, bd, dk, dd
for k = 1, #fk do
  if types[ft[k]] and fk[k] >= %(lo)d and fk[k] <= %(hi)d then
    local a, o = ap.latLon(fa[k])
    local d = geo.distance(lat, lon, a, o) / 1852
    if not bd or d < bd then best, bd = k, d end
    if dest and ap.ident(fa[k]) == dest and (not dd or d < dd) then dk, dd = k, d end
  end
end
local pick, d, why = best, bd, 'nearest'
if dk and dd <= range then pick, d, why = dk, dd, 'destination' end
if not pick then return { err = 'no ATIS in the COM band' } end
local err = beamngFlight_core.radio('active', fk[pick])
local label, signal = nil, nil
if radio and radio.receiveAt then label, signal = radio.receiveAt(fk[pick], lat, lon, altM) end
return { why = why, ident = ap.ident(fa[pick]), khz = fk[pick], nm = d, destNm = dd, err = err,
  heard = label, signal = signal }
'''


def atis(args):
    d = state()
    f = d['fields']
    dest = args.dest
    if not dest:
        wps = (lua('return package.loaded["beamngFlight/nav"].plan()') or {}).get('waypoints') or []
        airports = [w['ident'] for w in wps if w.get('kind') == 'airport']
        dest = airports[-1] if airports else None
    r = lua(ATIS_LUA % {'lat': f['lat'], 'lon': f['lon'], 'alt': f['alt'], 'range': float(args.range),
                        'dest': json.dumps(dest) if dest else 'nil', 'lo': COM_MIN, 'hi': COM_MAX,
                        'types': ', '.join(f"['{t}'] = true" for t in ATIS_TYPES)})
    if not isinstance(r, dict) or r.get('err'):
        sys.exit('atis: ' + str(r.get('err') if isinstance(r, dict) else r))
    dest_part = f", {dest} {r['destNm']:.0f} NM" if r.get('destNm') is not None else ''
    sig = f", signal {r['signal']:.2f}" if r.get('signal') is not None else ''
    refused = f" REFUSED: {r['err']}" if r.get('err') else ''
    print(f"{r['why']}: {r['ident']} ATIS {r['khz'] / 1000:.3f} MHz, {r['nm']:.0f} NM{dest_part}{sig}{refused}")


# --- descent ------------------------------------------------------------------------------------------------------

def sigma_isa(h_ft):
    """standard-atmosphere density ratio (troposphere formula; fine below about 36,000 ft)"""
    return max(0.05, 1 - 6.8756e-6 * h_ft) ** 4.2559


class Air:
    """TAS for an IAS at a height, from the game's air: the measured density ratio at the plane's height, blended
    linearly to standard at sea level"""

    def __init__(self, h0_ft, ias_kt, tas_kt):
        self.h0 = max(1.0, h0_ft)
        self.c = ((ias_kt / tas_kt) ** 2 / sigma_isa(h0_ft)) if tas_kt > 1 and ias_kt > 1 else 1.0

    def tas(self, ias_kt, h_ft):
        s = sigma_isa(h_ft) * (1 + (self.c - 1) * max(0.0, h_ft) / self.h0)
        return ias_kt / math.sqrt(max(0.05, s))


def descent_distance(air, ias, wind, h_top, h_bottom, vs):
    """NM covered descending from h_top to h_bottom at vs fpm, holding ias; and the minutes it takes"""
    h, x, t = h_bottom, 0.0, 0.0
    for _ in range(MAX_STEPS):
        if h >= h_top:
            return x, t
        dt = 1 / 60                                     # one second, in minutes
        x += (air.tas(ias, h) + wind) * dt / 60
        h += vs * dt
        t += dt
    raise RuntimeError('descent integration hit its step cap')


def fly(air, ias, wind, h0, start_nm, vs, h_bottom, marks):
    """altitude and minutes at each mark (NM from the plane): level to start_nm, then down at vs to h_bottom"""
    out, h, x, t, i = [], h0, 0.0, 0.0, 0
    for _ in range(MAX_STEPS):
        while i < len(marks) and x >= marks[i][1]:
            out.append((marks[i][0], marks[i][1], h, t))
            i += 1
        if i >= len(marks):
            return out
        dt = 1 / 60
        x += (air.tas(ias, h) + wind) * dt / 60
        if x > start_nm:
            h = max(h_bottom, h - vs * dt)
        t += dt
    raise RuntimeError('profile integration hit its step cap')


def plan_marks(d, fix):
    """[(ident, NM along the plan from the plane)] from the next waypoint through fix"""
    nav = d.get('nav') or {}
    p = lua('return package.loaded["beamngFlight/nav"].plan()') or {}
    wps, idx = p.get('waypoints') or [], nav.get('toIndex')
    if not wps or not idx:
        sys.exit('descent: no active flight plan')
    marks, x = [], (nav.get('dis') or 0) / NM
    for i in range(idx - 1, len(wps)):               # (toIndex is 1-based, as in Lua)
        if i > idx - 1:
            x += (wps[i].get('legDis') or 0) / NM
        marks.append((wps[i]['ident'], x))
        if wps[i]['ident'].upper() == fix.upper():
            return marks
    sys.exit(f'descent: {fix} is not ahead in the plan (next: {wps[idx - 1]["ident"]})')


def descent(args):
    d = state()
    f = d['fields']
    h0, ias_now, tas_now, gs = f['alt'] / FT, f['ias'] * KT, f['tas'] * KT, f['gs'] * KT
    ias = args.ias or ias_now
    air, wind = Air(h0, ias_now, tas_now), gs - tas_now
    marks = plan_marks(d, args.to)
    total = marks[-1][1]
    if args.at >= h0:
        sys.exit(f'descent: already at or below {args.at:.0f} ft ({h0:.0f})')

    lo, hi = 100.0, 8000.0                          # VS needed starting now (bisection, bounded)
    if descent_distance(air, ias, wind, h0, args.at, hi)[0] > total:
        need = None
    else:
        for _ in range(40):
            mid = (lo + hi) / 2
            if descent_distance(air, ias, wind, h0, args.at, mid)[0] > total:
                lo = mid
            else:
                hi = mid
        need = hi
    print(f"{args.to.upper()} {total:.1f} NM ahead, cross at {args.at:.0f} ft; now {h0:.0f} ft, IAS {ias_now:.0f} kt"
          f" (planned {ias:.0f}), GS {gs:.0f} kt, wind component {wind:+.0f} kt")
    print(f"starting now: {need:.0f} fpm" if need else 'starting now: more than 8,000 fpm: too late')

    choices = [args.vs] if args.vs else sorted({int(math.ceil((need or 8000) / 50) * 50) + k for k in (0, 200, 400)})
    for vs in choices:
        dist, mins = descent_distance(air, ias, wind, h0, args.at, vs)
        start = total - dist
        if start < 0:
            print(f"\n{vs:.0f} fpm: needs {dist:.1f} NM, {-start:.1f} NM more than is left: too shallow")
            continue
        before = max((m for m in marks if m[1] <= start), key=lambda m: m[1], default=None)
        where = f", {start - before[1]:.1f} NM after {before[0]}" if before else ''
        print(f"\n{vs:.0f} fpm: start {dist:.1f} NM before {args.to.upper()}, {start:.1f} NM from here{where}; "
              f"{mins:.1f} min descending")
        for ident, x, h, t in fly(air, ias, wind, h0, start, vs, args.at, marks):
            print(f"  {ident:<8} {x:6.1f} NM  {h:7.0f} ft  +{t:4.1f} min")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    sub.add_parser('status').set_defaults(fn=status)
    a = sub.add_parser('atis')
    a.add_argument('--dest')
    a.add_argument('--range', type=float, default=60)
    a.set_defaults(fn=atis)
    s = sub.add_parser('descent')
    s.add_argument('--to', required=True)
    s.add_argument('--at', type=float, required=True)
    s.add_argument('--ias', type=float)
    s.add_argument('--vs', type=float)
    s.set_defaults(fn=descent)
    args = ap.parse_args()
    args.fn(args)


if __name__ == '__main__':
    main()
