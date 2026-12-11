#!/usr/bin/env python3
"""Copy Little Navmap flight plans into BeamNG.Flight's plans folder, under lowercase names (Linux).

BeamNG.drive on Linux can't open a file with capital letters in its name in its user folder (it looks names up in
lowercase), and Little Navmap names plans like "IFR Denver (KDEN) to Aspen (KASE).lnmpln". This copies each
.lnmpln from Little Navmap's folder into BeamNG.Flight's plans folder as "ifr denver (kden) to aspen (kase).lnmpln",
where the MFD's PLANS page lists it. GPX exports (.gpx) are copied too, from the folder and the folders directly
inside it (e.g. a GPX folder): they're the one export with the procedure waypoints (a stopgap in BeamNG.Flight). Your files in Little Navmap's folder are never changed; a copy is only
rewritten when its plan changed, and nothing is ever deleted.

Not needed on Windows, or on Linux when BeamNG's user folder is on a case-insensitive (ext4 casefold) file system.

  python3 lnm-plans-to-beamng.py            copy once
  python3 lnm-plans-to-beamng.py --watch    keep copying as you save plans in Little Navmap (Ctrl+C to stop)
  --from DIR   Little Navmap's plans folder (default: ~/Documents/Little Navmap Files/Flight Plans)
  --to DIR     BeamNG.Flight's plans folder (default: <BeamNG user folder>/settings/beamngflight/plans)

Part of BeamNG.Flight (https://github.com/dark-swordsman/BeamNG.Flight), docs/guide/mfd.md "Little Navmap plans".
Python 3, standard library only.
"""
import argparse
import os
import shutil
import sys
import time

warned = set()   # name clashes already reported (watch mode would repeat them every pass)

WATCH_EVERY_S = 2
EXTENSIONS = ('.lnmpln', '.gpx')


def default_from():
    return os.path.expanduser('~/Documents/Little Navmap Files/Flight Plans')


def default_to():
    data = os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share')
    return os.path.join(data, 'BeamNG', 'BeamNG.drive', 'current', 'settings', 'beamngflight', 'plans')


def copy_all(src_dir, dst_dir, quiet=False):
    """Copy new or changed plans; returns how many were copied."""
    found = []   # (path, file name): plans in the folder, and in the folders directly inside it
    try:
        for entry in sorted(os.scandir(src_dir), key=lambda e: e.name):
            if entry.is_dir():
                try:
                    found += [(os.path.join(entry.path, n), n) for n in sorted(os.listdir(entry.path))]
                except OSError:
                    pass
            else:
                found.append((entry.path, entry.name))
    except OSError as e:
        print(f'cannot read {src_dir}: {e}', file=sys.stderr)
        return 0
    seen, copied = {}, 0
    for src, name in found:
        if not name.lower().endswith(EXTENSIONS):
            continue
        low = name.lower()
        if low in seen:
            if src not in warned:
                warned.add(src)
                print(f'skipped "{src}": same lowercase name as "{seen[low]}"', file=sys.stderr)
            continue
        seen[low] = src
        dst = os.path.join(dst_dir, low)
        try:
            if os.path.exists(dst) and os.path.getmtime(dst) >= os.path.getmtime(src):
                continue
            os.makedirs(dst_dir, exist_ok=True)
            shutil.copy2(src, dst)
            copied += 1
            print(f'copied "{name}" -> {low}', flush=True)
        except OSError as e:
            print(f'cannot copy "{name}": {e}', file=sys.stderr)
    if not quiet and copied == 0:
        print('nothing new to copy')
    return copied


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--from', dest='src', default=default_from(), help="Little Navmap's plans folder")
    ap.add_argument('--to', dest='dst', default=default_to(), help="BeamNG.Flight's plans folder")
    ap.add_argument('--watch', action='store_true', help='keep copying as plans are saved (Ctrl+C to stop)')
    a = ap.parse_args()
    if not os.path.isdir(a.src):
        sys.exit(f'no folder {a.src}: give Little Navmap\'s plans folder with --from')
    print(f'from {a.src}\nto   {a.dst}', flush=True)
    copy_all(a.src, a.dst, quiet=a.watch)
    if a.watch:
        print('watching; Ctrl+C to stop', flush=True)
        try:
            while True:
                time.sleep(WATCH_EVERY_S)
                copy_all(a.src, a.dst, quiet=True)
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
