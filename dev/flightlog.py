#!/usr/bin/env python3
"""Summarize a flight recording (development only, #120): a CSV from beamngFlightDev_recorder
(dev/beamng_flight_dev/lua/ge/extensions/beamngFlightDev/recorder.lua), in <user folder>/beamng_flight_dev/flights/.

  python3 dev/flightlog.py                 the newest recording
  python3 dev/flightlog.py <file.csv>      that one (or a .csv.gz: dev/flightzip.py zips old ones)
  python3 dev/flightlog.py --list          the recordings, newest first

Prints, in aviation units (ft, kt, ft/min), all in game time:
  - takeoff: where the roll starts (ground speed over 2 kt with the throttle over half), lift-off (10 ft above the
    start), the time and distance between them and the speeds at lift-off;
  - climb: per 1,000 ft band climbed through, the mean vertical speed, IAS, TAS and throttle;
  - level stretches: 30 s or more within 100 ft/min of level above 60 kt, with the speed at the end and how fast it was still
    changing (near 0 at full throttle: the top speed at that height).
  - stages, when the recording has them (a test plan flown by the test pilot, #123): per stage its length, and for
    IAS, altitude and heading measured against the autopilot's bug at the stage's end: where it started and ended,
    the overshoot past the bug, when it settled (stayed within 2 kt / 50 ft / 2 deg to the end) and the period of
    any swing around the bug (from its crossings).
Charts of the same recording: http://127.0.0.1:51918/flight (the debug server).
"""
import csv
import gzip
import os
import sys

FT, KT, FPM = 3.28084, 1.943844, 196.8504


def user_folder():
    """BeamNG's user folder: $BEAMNG_USER, else asked from the running game (dev/remote.py)"""
    if os.environ.get('BEAMNG_USER'):
        return os.environ['BEAMNG_USER']
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import remote
    try:
        ok, p = remote.send('lua', 'return FS:getUserPath()')
    except OSError as e:
        sys.exit('set BEAMNG_USER to the user folder, or start the game: ' + str(e))
    return p


DIR = None


def load(path):
    # (recordings older than a week are gzipped by dev/flightzip.py, #140)
    with (gzip.open(path, 'rt', newline='') if path.endswith('.gz') else open(path, newline='')) as f:
        r = csv.DictReader(f)
        rows = []
        for d in r:
            row = {}
            for k, v in d.items():
                if v in ('', None):
                    row[k] = None
                else:
                    try:
                        row[k] = float(v)
                    except ValueError:
                        row[k] = v
            rows.append(row)
    return rows


def num(row, k, default=None):
    v = row.get(k)
    return v if isinstance(v, float) else default


def height(row):
    """the best height above the ground we have: radar altitude, else height above the terrain"""
    for k in ('ra_m', 'agl_m'):
        if num(row, k) is not None:
            return num(row, k)
    return None


def takeoff(rows):
    # (a roll starts slow: a recording begun in the air has no takeoff)
    start = next((i for i, r in enumerate(rows) if 2 / KT < num(r, 'gs_mps', 0) < 30 / KT
                  and num(r, 'throttle', 0) > 0.5), None)
    if start is None:
        return None
    a0 = num(rows[start], 'alt_m')
    dist, lift = 0.0, None
    for i in range(start + 1, len(rows)):
        r, p = rows[i], rows[i - 1]
        dist += (num(r, 'gs_mps', 0) + num(p, 'gs_mps', 0)) / 2 * (r['t_s'] - p['t_s'])
        if a0 is not None and num(r, 'alt_m') is not None and r['alt_m'] - a0 > 10 / FT:
            lift = i
            break
    if lift is None:
        return {'start': rows[start]['t_s'], 'lift': None}
    r = rows[lift]
    return {'start': rows[start]['t_s'], 'lift': r['t_s'], 'time': r['t_s'] - rows[start]['t_s'], 'dist': dist,
            'ias': num(r, 'ias_mps', 0) * KT, 'gs': num(r, 'gs_mps', 0) * KT, 'pitch': num(r, 'pitch_deg', 0)}


def climb(rows):
    bands = {}
    for i in range(1, len(rows)):
        r, p = rows[i], rows[i - 1]
        vs, alt = num(r, 'vs_mps'), num(r, 'alt_m')
        if vs is None or alt is None or vs < 1 / FPM * 100:
            continue
        dt = r['t_s'] - p['t_s']
        b = int(alt * FT // 1000)
        s = bands.setdefault(b, {'t': 0, 'vs': 0, 'ias': 0, 'tas': 0, 'thr': 0})
        s['t'] += dt
        s['vs'] += vs * FPM * dt
        s['ias'] += num(r, 'ias_mps', 0) * KT * dt
        s['tas'] += num(r, 'tas_mps', 0) * KT * dt
        s['thr'] += num(r, 'throttle', 0) * 100 * dt
    return [(b * 1000, {k: (v / s['t'] if k != 't' else v) for k, v in s.items()}) for b, s in sorted(bands.items())
            if s['t'] >= 3]


def level(rows, min_s=30, tol_fpm=100):
    out, i = [], 0
    while i < len(rows):
        j = i
        while (j < len(rows) and num(rows[j], 'vs_mps') is not None and abs(rows[j]['vs_mps'] * FPM) <= tol_fpm
               and num(rows[j], 'ias_mps', 0) * KT > 60):   # (not the ground: taxiing, the roll)
            j += 1
        if j > i and rows[j - 1]['t_s'] - rows[i]['t_s'] >= min_s:
            seg = rows[i:j]
            end = seg[-1]
            # speed change over the stretch's last 15 s
            back = next((r for r in reversed(seg) if end['t_s'] - r['t_s'] >= 15), seg[0])
            dt = end['t_s'] - back['t_s']
            acc = (num(end, 'ias_mps', 0) - num(back, 'ias_mps', 0)) * KT / dt * 60 if dt > 0 else 0
            h = height(end)
            out.append({'from': seg[0]['t_s'], 'to': end['t_s'], 'alt': num(end, 'alt_m', 0) * FT,
                        'agl': h * FT if h is not None else None, 'ias': num(end, 'ias_mps', 0) * KT,
                        'tas': num(end, 'tas_mps', 0) * KT, 'thr': num(end, 'throttle', 0) * 100,
                        'acc': acc, 'pitch': num(end, 'pitch_deg', 0)})
        i = max(j, i + 1)
    return out


# per stage: (name, value column, bug column, to these units, settled within, wraps at 360)
STEP = [('IAS kt', 'ias_mps', 'ap_spd', KT, 2, False), ('alt ft', 'alt_m', 'ap_alt', FT, 50, False),
        ('hdg deg', 'heading_deg', 'ap_hdg', 1, 2, True)]


def stages(rows):
    """consecutive rows with the same stage label: [(name, rows)]"""
    out = []
    for r in rows:
        name = r.get('stage')
        if name is None:
            continue
        name = str(name)
        if out and out[-1][0] == name:
            out[-1][1].append(r)
        else:
            out.append((name, [r]))
    return out


def step(seg, col, bug, k, within, wraps):
    """how a value went to the stage's bug: None when either is missing"""
    target = num(seg[-1], bug)
    pts = [(r['t_s'], num(r, col)) for r in seg if num(r, col) is not None]
    if target is None or len(pts) < 2:
        return None
    t0 = pts[0][0]
    err = []
    for t, v in pts:
        e = (v - target) * k
        if wraps:
            e = (e + 180) % 360 - 180
        err.append((t - t0, e))
    first = err[0][1]
    # overshoot: the farthest past the bug on the other side from where it started
    past = [-e if first > 0 else e for _, e in err]
    over = max(0.0, max(past)) if abs(first) > within else None
    settled = None
    for t, e in reversed(err):
        if abs(e) > within:
            break
        settled = t
    # crossings of the bug (with a dead band of half the tolerance, so noise isn't counted): period from them
    cross, side = [], 0
    for t, e in err:
        s = 1 if e > within / 2 else -1 if e < -within / 2 else 0
        if s and side and s != side:
            cross.append(t)
        if s:
            side = s
    period = (cross[-1] - cross[0]) / (len(cross) - 1) * 2 if len(cross) >= 3 else None
    return {'from': first, 'to': err[-1][1], 'over': over, 'settled': settled, 'period': period,
            'swings': len(cross), 'target': target * k}


def mmss(s):
    return '%d:%02d' % (s // 60, s % 60)


def main():
    global DIR
    args = sys.argv[1:]
    if not (args and os.path.isfile(args[0])):
        DIR = os.path.join(user_folder(), 'beamng_flight_dev', 'flights')
    files = sorted((f for f in os.listdir(DIR) if f.endswith(('.csv', '.csv.gz'))), reverse=True) if DIR and os.path.isdir(DIR) else []
    if args == ['--list']:
        for f in files:
            print(f, '%d kB' % (os.path.getsize(os.path.join(DIR, f)) // 1024))
        return
    if args and args[0].startswith('-'):
        sys.exit(__doc__)
    path = args[0] if args else (os.path.join(DIR, files[0]) if files else None)
    if not path:
        sys.exit('no recordings in ' + DIR)
    if not os.path.exists(path) and os.path.exists(os.path.join(DIR, path)):
        path = os.path.join(DIR, path)
    rows = [r for r in load(path) if isinstance(r.get('t_s'), float)]
    if not rows:
        sys.exit('empty recording')
    print('%s: %d rows, %s of game time' % (os.path.basename(path), len(rows), mmss(rows[-1]['t_s'])))
    m = [num(r, 'mass_kg') for r in rows if num(r, 'mass_kg') is not None]
    if m:
        print('mass %.0f kg at the start, %.0f at the end' % (m[0], m[-1]))

    t = takeoff(rows)
    print('\nTakeoff')
    if not t:
        print('  none (no roll with the throttle over half)')
    elif t['lift'] is None:
        print('  roll from %s, no lift-off' % mmss(t['start']))
    else:
        print('  roll from %s, lift-off at %s: %.0f s, %.0f ft (%.0f m), IAS %.0f kt, GS %.0f kt, pitch %.1f°'
              % (mmss(t['start']), mmss(t['lift']), t['time'], t['dist'] * FT, t['dist'], t['ias'], t['gs'], t['pitch']))

    c = climb(rows)
    print('\nClimb (vertical speed over 100 ft/min), per 1,000 ft band')
    if not c:
        print('  none')
    else:
        print('  %9s %6s %9s %7s %7s %9s' % ('band ft', 'time s', 'VS ft/min', 'IAS kt', 'TAS kt', 'throttle'))
        for b, s in c:
            print('  %9s %6.0f %9.0f %7.0f %7.0f %8.0f%%' % ('%d+' % b, s['t'], s['vs'], s['ias'], s['tas'], s['thr']))

    lv = level(rows)
    print('\nLevel stretches (30 s or more within 100 ft/min, above 60 kt)')
    if not lv:
        print('  none')
    else:
        print('  %-13s %8s %7s %7s %9s %12s %7s' % ('time', 'alt ft', 'IAS kt', 'TAS kt', 'throttle', 'IAS kt/min', 'pitch'))
        for s in lv:
            print('  %-13s %8.0f %7.0f %7.0f %8.0f%% %12.1f %6.1f°' % (
                mmss(s['from']) + '-' + mmss(s['to']), s['alt'], s['ias'], s['tas'], s['thr'], s['acc'], s['pitch']))

    st = stages(rows)
    if st:
        print('\nStages (error = value - the bug at the stage\'s end; settled: within 2 kt / 50 ft / 2 deg from then on)')
        for name, seg in st:
            print('  %-20s %s-%s (%.0f s)' % (name, mmss(seg[0]['t_s']), mmss(seg[-1]['t_s']),
                                              seg[-1]['t_s'] - seg[0]['t_s']))
            for label, col, bug, k, within, wraps in STEP:
                r = step(seg, col, bug, k, within, wraps)
                if not r or (abs(r['from']) <= within and r['swings'] < 3 and abs(r['to']) <= within):
                    continue   # (nothing happened to this one in the stage)
                print('    %-8s bug %6.0f  error %+7.1f -> %+7.1f  overshoot %s  settled %s  swings %d%s' % (
                    label, r['target'], r['from'], r['to'],
                    '%.1f' % r['over'] if r['over'] is not None else '-',
                    '%.0f s' % r['settled'] if r['settled'] is not None else 'no',
                    r['swings'], ', period %.0f s' % r['period'] if r['period'] else ''))
            thr = [num(r, 'throttle') for r in seg if num(r, 'throttle') is not None]
            if thr:
                print('    throttle %.0f-%.0f%%, %.0f%% at the end' % (min(thr) * 100, max(thr) * 100, thr[-1] * 100))


if __name__ == '__main__':
    main()
