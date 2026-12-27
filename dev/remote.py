#!/usr/bin/env python3
"""Drive the running game from a terminal (development only), through the dev mod's beamngFlightDev_remote
(dev/beamng_flight_dev/lua/ge/extensions/beamngFlightDev/remote.lua), which listens for UDP on 127.0.0.1.

  python3 dev/remote.py reload beamngFlight_core     reload a GE extension (beamngFlight_core also unloads the
                                                     vehicle side, so ap.lua / probe.lua load fresh)
  python3 dev/remote.py vreload beamngFlight_ap      reload an extension in the player's vehicle
  python3 dev/remote.py lua 'be:getPlayerVehicleID(0)'   run GE Lua (an expression or statements), print the result
  python3 dev/remote.py vlua 'obj:getRelativeAirDensity()'   the same in the player's vehicle (its own Lua VM)
  python3 dev/remote.py js 'return document.title'   the body of an async function in the game's UI page, print what it
                                                     returns (UI tests: dev/uitest.py)
  python3 dev/remote.py plan start dev/testplans/737-steps.json   fly a test plan (beamngFlightDev_testpilot, #123;
                                                     the format: dev/testplans/README.md)
  python3 dev/remote.py plan status                  its stage, what it waits for; or how the last one ended
  python3 dev/remote.py plan skip                    skip the stage it's in (marked skipped; the next one starts)
  python3 dev/remote.py plan stop                    stop it (the autopilot holds altitude and the start's speed)

The free camera and screenshots (to look at a visual test without dark): beamngFlightDev_remote.cam(x, y, z, yaw,
pitchDown), .camAt(dist, yaw, pitchDown[, x, y, z]) and .shot(name), which returns the JPG's path, e.g.
  python3 dev/remote.py lua 'return beamngFlightDev_remote.shot("test")'
"""
import json
import socket
import sys

PORT = 51917
TIMEOUT_S = 5
JS_TIMEOUT_S = 22    # (the game gives up on the page after 20 s)


def send(kind, arg):
    """One command to the game; returns (ok, text). Raises OSError when nothing answers."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(JS_TIMEOUT_S if kind == 'js' else TIMEOUT_S)
    try:
        s.sendto(json.dumps({'id': 1, 'kind': kind, 'arg': arg}).encode(), ('127.0.0.1', PORT))
        data, _ = s.recvfrom(65536)
    except (socket.timeout, ConnectionRefusedError) as e:
        raise OSError('no answer from the game (running, with the beamng_flight_dev mod?)') from e
    finally:
        s.close()
    r = json.loads(data)
    return bool(r.get('ok')), r.get('text')


def plan(args):
    """plan start <file> | status | stop: (kind, arg) for send"""
    if args[:1] == ['start'] and len(args) == 2:
        with open(args[1]) as f:
            # (parsed here: a broken file fails in the terminal; as compact ASCII JSON, whose string literal is also a
            # valid Lua one: no \u escapes left at the outer level)
            text = json.dumps(json.load(f))
        return 'lua', 'return beamngFlightDev_testpilot.start(%s)' % json.dumps(text, ensure_ascii=False)
    if args in (['status'], ['stop'], ['skip']):
        return 'lua', 'return beamngFlightDev_testpilot.%s()' % args[0]
    sys.exit(__doc__)


def main():
    if sys.argv[1:2] == ['plan']:
        try:
            ok, t = send(*plan(sys.argv[2:]))
        except OSError as e:
            sys.exit(str(e))
        print(t if isinstance(t, str) else json.dumps(t, indent=1))
        sys.exit(0 if ok else 1)
    if len(sys.argv) != 3 or sys.argv[1] not in ('reload', 'vreload', 'lua', 'vlua', 'js'):
        sys.exit(__doc__)
    try:
        ok, t = send(sys.argv[1], sys.argv[2])
    except OSError as e:
        sys.exit(str(e))
    print(t if isinstance(t, str) else json.dumps(t, indent=1))
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
