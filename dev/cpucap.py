#!/usr/bin/env python3
"""cpucap.py (development only): cap BeamNG.Earth's CPU time from Mod Dev Tools.

BeamNG.Earth's own core limit doesn't hold while its world loading is behind (its "catch-up boost" widens onto the
game's cores: docs/QUIRKS.md), so this caps it from outside, with a cgroup v2 CPU quota (cpu.max) on the cgroup its
server runs in. The game's Lua can't do this itself (its io / os.execute are sandboxed), so the game asks this helper
over UDP on 127.0.0.1 (beamngFlightDev_tools in dev/beamng_flight_dev).

Every few seconds, and on each request, it:
  - finds BeamNG.Earth's server process and its cgroup;
  - moves any BeamNG.drive process out of that cgroup into the game's own (its CEF helpers can land there), so the
    game is never capped; refuses when the game's main process shares the cgroup;
  - writes cpu.max: <cpus> x 100000 per 100000 us, or "max" (no cap).
The chosen value is kept in $XDG_STATE_HOME/beamng-flight-dev/cpucap (none: no cap) and applied again next time.

Requests (JSON): {"cmd": "get"} or {"cmd": "set", "cpus": N or null}. Answer: {"ok", "cpus", "applied", "cgroup",
"earth", "moved", "error"}. Started by dev/earth.sh; also runs on its own. Exits once BeamNG.Earth has been gone for a
while, or when another copy already listens.
"""
import json
import os
import socket
import sys
import time

PORT = 51919
ENFORCE_S = 2
GONE_EXIT_S = 60          # BeamNG.Earth seen, then gone this long: exit
NEVER_SEEN_EXIT_S = 600   # never seen in this long: exit
CG_ROOT = "/sys/fs/cgroup"
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "beamng-flight-dev", "cpucap")


def log(msg):
    print(time.strftime("%H:%M:%S") + " cpucap: " + msg, flush=True)


def load_cpus():
    try:
        with open(STATE) as f:
            v = f.read().strip()
        return int(v) if v else None
    except (OSError, ValueError):
        return None


def save_cpus(cpus):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        f.write("" if cpus is None else str(cpus))


def procs():
    """(pid, argv) of every process we can read"""
    for d in os.listdir("/proc"):
        if d.isdigit():
            try:
                with open(f"/proc/{d}/cmdline", "rb") as f:
                    argv = [a.decode(errors="replace") for a in f.read().split(b"\0") if a]
                if argv:
                    yield int(d), argv
            except OSError:
                pass


def cgroup_of(pid):
    with open(f"/proc/{pid}/cgroup") as f:
        for line in f:
            if line.startswith("0::"):
                return CG_ROOT + line[3:].strip()
    raise OSError("no cgroup v2 entry for " + str(pid))


def find():
    """(Earth's server pid or None, the game's main pid or None, the game's other pids)"""
    earth = game = None
    helpers = []
    for pid, argv in procs():
        exe = os.path.basename(argv[0])
        if exe == "BeamNG.Earth" and "--server" in argv:
            earth = pid
        elif exe == "BeamNG.drive.x64":
            if any(a.startswith("--type=") for a in argv):
                helpers.append(pid)
            else:
                game = pid
    return earth, game, helpers


def enforce(cpus):
    """apply the cap; the answer for the game"""
    out = {"ok": False, "cpus": cpus, "applied": None, "cgroup": None, "earth": False, "moved": [], "error": None}
    earth, game, helpers = find()
    if not earth:
        out["error"] = "BeamNG.Earth's server isn't running"
        return out
    out["earth"] = True
    try:
        cg = cgroup_of(earth)
        out["cgroup"] = os.path.relpath(cg, CG_ROOT)
        game_cg = cgroup_of(game) if game else None
        if game_cg == cg:
            out["error"] = "the game runs in BeamNG.Earth's cgroup: not capping it"
            return out
        if game_cg:   # (the game's processes out of Earth's cgroup, into the game's own)
            for pid in helpers:
                try:
                    if cgroup_of(pid) == cg:
                        with open(os.path.join(game_cg, "cgroup.procs"), "w") as f:
                            f.write(str(pid))
                        out["moved"].append(pid)
                        log(f"moved game process {pid} out of BeamNG.Earth's cgroup")
                except OSError as e:
                    log(f"could not move game process {pid}: {e}")
        want = "max 100000" if cpus is None else f"{cpus * 100000} 100000"
        path = os.path.join(cg, "cpu.max")
        with open(path) as f:
            cur = f.read().strip()
        if cur != want:
            with open(path, "w") as f:
                f.write(want)
            log(f"{out['cgroup']}: cpu.max {cur!r} -> {want!r}")
        with open(path) as f:
            out["applied"] = f.read().strip()
        out["ok"] = True
    except OSError as e:
        out["error"] = str(e)
    return out


def main():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind(("127.0.0.1", PORT))
    except OSError:
        log(f"another copy listens on 127.0.0.1:{PORT}; exiting")
        return 0
    sock.settimeout(ENFORCE_S)
    cpus = load_cpus()
    log(f"listening on 127.0.0.1:{PORT}; cap: {cpus if cpus is not None else 'none'} CPUs")
    started = time.monotonic()
    seen = None   # last time BeamNG.Earth was running
    last = None
    while True:
        try:
            data, addr = sock.recvfrom(4096)
        except socket.timeout:
            data = addr = None
        if data:
            try:
                req = json.loads(data)
                if req.get("cmd") == "set":
                    v = req.get("cpus")
                    cpus = None if v is None else max(1, min(os.cpu_count() or 64, int(v)))
                    save_cpus(cpus)
                    log(f"cap set to {cpus if cpus is not None else 'none'}")
            except (ValueError, TypeError, AttributeError) as e:
                sock.sendto(json.dumps({"ok": False, "error": "bad request: " + str(e)}).encode(), addr)
                continue
        last = enforce(cpus)
        if last["earth"]:
            seen = time.monotonic()
        if addr:
            sock.sendto(json.dumps(last).encode(), addr)
        now = time.monotonic()
        if (seen and now - seen > GONE_EXIT_S) or (not seen and now - started > NEVER_SEEN_EXIT_S):
            log("BeamNG.Earth is gone; exiting")
            return 0


if __name__ == "__main__":
    sys.exit(main())
