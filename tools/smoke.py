#!/usr/bin/env python3
"""Smoke test a release zip in the real game, as a player would have it (docs/RELEASING.md has the whole test).

  python3 tools/smoke.py setup ZIP     game closed: set the development copy and our saved settings aside, install ZIP
  python3 tools/smoke.py check [--version X.Y.Z] [--model MODEL]
                                       game running: what the mod reports (version, where it loaded from, each
                                       source's state, the plane) and the log's beamngFlight errors and warnings
  python3 tools/smoke.py plane MODEL [CONFIG]   replace the player's vehicle (e.g. cl215 vehicles/cl215/unbranded.pc)
  python3 tools/smoke.py map LEVEL     load a map by its folder name (e.g. west_coast_usa)
  python3 tools/smoke.py log           the log check alone (works with the game closed)
  python3 tools/smoke.py restore       game closed: remove the zip, put the development copy and settings back

"As a player would have it" means: the zip in mods/ (as a manual download from GitHub is), no symlinked development
copy, no saved settings or layout (a first install: a missing default only shows there, while the upgrade path is
what the development copy runs every day). The dev-only mod (beamng_flight_dev) stays: check, plane and map talk to
the game through its remote. Players don't have it; release.sh checks that shipped code never mentions it.

The user folder is $BEAMNG_USER_DIR, else Linux's default. Everything set aside goes to <user folder>/
beamng_flight_smoke/ with a list of what came from where; restore puts back exactly that and removes the folder.
"""
import json
import os
import re
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'dev'))
import remote  # noqa: E402  (dev/remote.py: the dev mod's UDP remote)

USER = os.environ.get('BEAMNG_USER_DIR') or os.path.expanduser('~/.local/share/BeamNG/BeamNG.drive/current')
BACKUP = os.path.join(USER, 'beamng_flight_smoke')
MANIFEST = os.path.join(BACKUP, 'manifest.json')
ZIP_NAME = 'beamng-flight.zip'   # the release asset's name, as a manual download lands in mods/
# what a player wouldn't have (paths in the user folder; the game writes names lower-cased: docs/QUIRKS.md)
ASIDE = [
    'mods/unpacked/beamng_flight',                          # the symlinked development copy
    'settings/beamngflight',                                # settings, saved plans, the autopilot's resume file
    'settings/ui_apps/layouts/beamng_flight.uilayout.json', # our UI layout (layout.lua)
    'temp/art/shapes/beamng_flight',                        # the game's cache of our shapes
    'temp/ui-layout-map.json',                              # which layout each type uses (BeamNG.Earth's may be ours)
]
LAYOUTS = 'settings/ui_apps/layouts'   # plus every layout with our app: one there means set up already (layout.lua)

COPIED = ['mods/db.json']   # the mod manager's list: kept so our dev copy comes back active
LOG = os.path.join(USER, 'beamng.log')
OURS = re.compile(r'beamngflight|beamng_flight', re.I)
DEV = re.compile(r'beamngflightdev|beamng_flight_dev', re.I)   # the dev-only mod's lines: players don't have it


def die(msg):
    sys.exit('smoke: ' + msg)


def game_running():
    return subprocess.run(['pgrep', '-f', r'BeamNG\.drive\.(x64|exe)'], capture_output=True).returncode == 0


def layouts_with_app():
    """Layouts (relative paths) that have our app: layout.lua's first start skips while any does."""
    out = []
    d = os.path.join(USER, LAYOUTS)
    for name in sorted(os.listdir(d)) if os.path.isdir(d) else []:
        if not name.endswith('.uilayout.json'):
            continue
        try:
            with open(os.path.join(d, name)) as f:
                apps = json.load(f).get('apps') or []
        except (OSError, ValueError, AttributeError):
            continue
        if any(isinstance(a, dict) and a.get('appName') == 'beamngFlight' for a in apps):
            out.append(f'{LAYOUTS}/{name}')
    return out


def aside_paths():
    return ASIDE + [p for p in layouts_with_app() if p not in ASIDE]


def setup(zip_path):
    if game_running():
        die('close the game first')
    if os.path.exists(BACKUP):
        die(f'{BACKUP} exists: a smoke test is already set up (restore first)')
    if not os.path.isfile(zip_path):
        die(f'no zip at {zip_path}')
    os.makedirs(BACKUP)
    moved = []
    for rel in aside_paths():
        src = os.path.join(USER, rel)
        if os.path.lexists(src):
            dst = os.path.join(BACKUP, 'aside', rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.move(src, dst)
            moved.append(rel)
    copied = []
    for rel in COPIED:
        src = os.path.join(USER, rel)
        if os.path.exists(src):
            dst = os.path.join(BACKUP, 'copied', rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
            copied.append(rel)
    installed = os.path.join('mods', ZIP_NAME)
    if os.path.lexists(os.path.join(USER, installed)):
        die(f'{installed} already there; remove it, then run restore and setup again')
    shutil.copy2(zip_path, os.path.join(USER, installed))
    with open(MANIFEST, 'w') as f:
        json.dump({'moved': moved, 'copied': copied, 'installed': installed}, f, indent=1)
    print(f'set aside: {", ".join(moved) or "nothing"}; installed {installed}')
    print('start the game (and BeamNG.Earth), then: python3 tools/smoke.py check --version X.Y.Z')


def restore():
    if game_running():
        die('close the game first')
    if not os.path.exists(MANIFEST):
        die(f'nothing to restore (no {MANIFEST})')
    with open(MANIFEST) as f:
        m = json.load(f)
    zip_in = os.path.join(USER, m['installed'])
    if os.path.lexists(zip_in):
        os.remove(zip_in)
    # what the test made (settings, cache, its layouts and type map) goes, whether or not there was one before
    for rel in set(aside_paths()) | set(m['moved']):
        dst = os.path.join(USER, rel)
        if os.path.lexists(dst):
            shutil.rmtree(dst) if os.path.isdir(dst) and not os.path.islink(dst) else os.remove(dst)
    for rel in m['moved']:
        dst = os.path.join(USER, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.move(os.path.join(BACKUP, 'aside', rel), dst)
    for rel in m['copied']:
        shutil.copy2(os.path.join(BACKUP, 'copied', rel), os.path.join(USER, rel))
    shutil.rmtree(BACKUP)
    print(f'restored: {", ".join(m["moved"])}; removed {m["installed"]}')


def lua(code):
    try:
        ok, text = remote.send('lua', code)
    except OSError as e:
        die(str(e))
    if not ok:
        die(f'game Lua failed: {text}')
    return text


def check_log():
    """Our errors (E lines naming our mod or its files) fail; our warnings are listed to read."""
    try:
        with open(LOG, errors='replace') as f:
            lines = f.read().splitlines()
    except OSError as e:
        print(f'FAIL  log: {e}')
        return False
    ours = [ln for ln in lines if OURS.search(ln) and not DEV.search(ln)]
    errors = [ln for ln in ours if '|E|' in ln]
    warnings = [ln for ln in ours if '|W|' in ln]
    for ln in errors[-20:]:
        print('      ' + ln.strip())
    print(f'{"FAIL" if errors else "ok  "}  log: {len(errors)} beamngFlight error line(s)')
    for ln in warnings[-10:]:
        print('      ' + ln.strip())
    print(f'{"note" if warnings else "ok  "}  log: {len(warnings)} beamngFlight warning line(s){" (read them)" if warnings else ""}')
    return not errors


def check(version=None, model=None):
    info = lua('''
      local core = rawget(_G, 'beamngFlight_core')
      local s = core and core.getState and core.getState() or {}
      local ok, v = pcall(readFile, '/lua/ge/extensions/beamngFlight/data/version.txt')
      local pv = be:getPlayerVehicle(0)
      local lay = package.loaded['beamngFlight/layout']
      return { layout = lay and lay.status() or nil,
        earthLayout = ui_appLayouts and ui_appLayouts.getLayoutForType and ui_appLayouts.getLayoutForType('beamngEarth') or nil,
        loaded = core ~= nil, version = ok and v or nil, level = getMissionFilename(),
        from = FS:getFileRealPath('/lua/ge/extensions/beamngFlight/core.lua'),
        sources = s.sources, plane = s.plane, model = pv and pv:getJBeamFilename() or nil }''')
    good = True

    def line(passed, what):
        nonlocal good
        good = good and passed
        print(f'{"ok  " if passed else "FAIL"}  {what}')

    line(info.get('loaded'), 'beamngFlight_core loaded')
    v = (info.get('version') or '').strip()
    line(bool(v) and (version is None or v == version), f'version {v or "missing (a development copy?)"}'
         + (f', expected {version}' if version else ''))
    frm = info.get('from') or ''
    line('unpacked/beamng_flight' not in frm, f'loaded from {frm or "?"}')
    print(f'      map {info.get("level")}, vehicle {info.get("model")}, plane {info.get("plane")}')
    for s in info.get('sources') or []:
        st = s.get('state')
        reason = f' ({s["reason"]})' if s.get('reason') else ''
        if st == 'error':
            line(False, f'source {s.get("name")}: error{reason}')
        else:
            print(f'{"ok  " if st == "ok" else "note"}  source {s.get("name")}: {st}{reason}')
    # the UI layout (layout.lua, #84): on BeamNG.Earth a first install makes the fresh layout and BeamNG.Earth uses it
    lay = info.get('layout') or {}
    if 'beamng_earth' in (info.get('level') or ''):
        line(lay.get('state') == 'ok', f'UI layout: {lay.get("state")} ({lay.get("reason")})')
        el = info.get('earthLayout') or ''
        line(el.endswith('/beamng_flight.uilayout.json'), f'BeamNG.Earth uses layout {el or "(its own)"}')
    else:
        print(f'note  UI layout: {lay.get("state")} ({lay.get("reason")})')
    if model:
        line(info.get('model') == model and info.get('plane') is True, f'flying {model} as a plane')
    good = check_log() and good
    print('PASS' if good else 'FAIL')
    return good


def main():
    a = sys.argv[1:]
    cmd = a[0] if a else ''
    if cmd == 'setup' and len(a) == 2:
        setup(a[1])
    elif cmd == 'restore' and len(a) == 1:
        restore()
    elif cmd == 'check':
        opts = dict(zip(a[1::2], a[2::2]))
        if len(a) % 2 == 0 or set(opts) - {'--version', '--model'}:
            sys.exit(__doc__)
        sys.exit(0 if check(opts.get('--version'), opts.get('--model')) else 1)
    elif cmd == 'log' and len(a) == 1:
        sys.exit(0 if check_log() else 1)
    elif cmd == 'plane' and len(a) in (2, 3):
        opts = f', {{config = {json.dumps(a[2])}}}' if len(a) == 3 else ''
        print(lua(f'core_vehicles.replaceVehicle({json.dumps(a[1])}{opts}) return "replacing with {a[1]}"'))
    elif cmd == 'map' and len(a) == 2:
        print(lua(f'core_levels.startLevel("/levels/{a[1]}/main.level.json") return "loading {a[1]}"'))
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
