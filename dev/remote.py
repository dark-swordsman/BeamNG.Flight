#!/usr/bin/env python3
"""Drive the running game from a terminal (development only), through the dev mod's beamngFlightDev_remote
(dev/beamng_flight_dev/lua/ge/extensions/beamngFlightDev/remote.lua), which listens for UDP on 127.0.0.1.

  python3 dev/remote.py reload beamngFlight_core     reload a GE extension (beamngFlight_core also unloads the
                                                     vehicle side, so ap.lua / probe.lua load fresh)
  python3 dev/remote.py vreload beamngFlight_ap      reload an extension in the player's vehicle
  python3 dev/remote.py lua 'be:getPlayerVehicleID(0)'   run GE Lua (an expression or statements), print the result

The free camera and screenshots (to look at a visual test without dark): beamngFlightDev_remote.cam(x, y, z, yaw,
pitchDown), .camAt(dist, yaw, pitchDown[, x, y, z]) and .shot(name), which returns the JPG's path, e.g.
  python3 dev/remote.py lua 'return beamngFlightDev_remote.shot("test")'
"""
import json
import socket
import sys

PORT = 51917
TIMEOUT_S = 5


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ('reload', 'vreload', 'lua'):
        sys.exit(__doc__)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(TIMEOUT_S)
    s.sendto(json.dumps({'id': 1, 'kind': sys.argv[1], 'arg': sys.argv[2]}).encode(), ('127.0.0.1', PORT))
    try:
        data, _ = s.recvfrom(65536)
    except (socket.timeout, ConnectionRefusedError):
        sys.exit('no answer from the game (running, with the beamng_flight_dev mod?)')
    r = json.loads(data)
    t = r.get('text')
    print(t if isinstance(t, str) else json.dumps(t, indent=1))
    sys.exit(0 if r.get('ok') else 1)


if __name__ == '__main__':
    main()
