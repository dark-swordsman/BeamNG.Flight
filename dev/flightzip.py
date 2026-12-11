#!/usr/bin/env python3
"""Gzip old flight recordings (development only, #140): the recorder's CSVs (beamngFlightDev_recorder, #120) in
<user folder>/beamng_flight_dev/flights/ grow by tens of MB a day of testing. A recording last written more than
DAYS ago becomes <name>.csv.gz beside it (about a tenth of the size) and the CSV is removed. dev/flightlog.py reads
the .gz ones too; the /flight charts (game Lua, no gzip) list only the unzipped ones, which is fine for old flights
(dark, 2026-12-10). dev/earth.sh runs it each time BeamNG.Earth starts.

  python3 dev/flightzip.py              recordings older than 7 days
  python3 dev/flightzip.py --days 3     older than 3 days
  python3 dev/flightzip.py --dry-run    say what it would do

The folder: $BEAMNG_USER/beamng_flight_dev/flights, else the native Linux user folder
(${XDG_DATA_HOME:-~/.local/share}/BeamNG/BeamNG.drive/current/). Doesn't need the game running.
"""
import argparse
import gzip
import os
import shutil
import sys
import time

DEFAULT_DAYS = 7


def flights_dir():
    user = os.environ.get('BEAMNG_USER') or os.path.join(
        os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share'), 'BeamNG', 'BeamNG.drive', 'current')
    return os.path.join(user, 'beamng_flight_dev', 'flights')


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--days', type=float, default=DEFAULT_DAYS, help='zip recordings older than this (default 7)')
    ap.add_argument('--dry-run', action='store_true', help="list what would be zipped, change nothing")
    ap.add_argument('--dir', default=flights_dir(), help='the recordings folder')
    a = ap.parse_args()
    if not os.path.isdir(a.dir):
        print(f'flightzip: no folder {a.dir}: nothing to do')
        return
    cutoff = time.time() - a.days * 86400
    n, before, after = 0, 0, 0
    for name in sorted(os.listdir(a.dir)):
        src = os.path.join(a.dir, name)
        if not name.endswith('.csv') or not os.path.isfile(src) or os.path.getmtime(src) > cutoff:
            continue   # (a recording still being written is never this old)
        dst = src + '.gz'
        size = os.path.getsize(src)
        if a.dry_run:
            print(f'would zip {name} ({size // 1024} kB)')
            n += 1
            continue
        try:
            tmp = dst + '.part'   # written whole first, so a crash never leaves a broken .gz in place of the CSV
            with open(src, 'rb') as fi, gzip.open(tmp, 'wb') as fo:
                shutil.copyfileobj(fi, fo)
            shutil.copystat(src, tmp)   # keep the recording's time
            os.replace(tmp, dst)
            os.remove(src)
        except OSError as e:
            print(f'flightzip: {name}: {e}', file=sys.stderr)
            continue
        n += 1
        before += size
        after += os.path.getsize(dst)
    if a.dry_run:
        print(f'flightzip: {n} recording(s) older than {a.days:g} days')
    elif n:
        print(f'flightzip: zipped {n} recording(s), {before // 1024} kB -> {after // 1024} kB')
    else:
        print(f'flightzip: no recordings older than {a.days:g} days')


if __name__ == '__main__':
    main()
