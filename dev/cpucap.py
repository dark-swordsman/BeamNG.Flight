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
The mode is kept in $XDG_STATE_HOME/beamng-flight-dev/cpucap ("": no cap, N, or "auto") and applied again next time.

AUTO: total CPU usage (/proc/stat) is sampled every POLL_S. When more than AUTO_HIGH_SHARE of the last AUTO_WINDOW_S's
samples are above AUTO_HIGH_PCT, the cap drops to one CPU below what BeamNG.Earth used in that window (its cgroup's
cpu.stat), then one more per window while that holds, down to AUTO_MIN_CPUS. When no more than AUTO_LOW_SHARE of the
last AUTO_UP_S's samples are at or above AUTO_LOW_PCT and BeamNG.Earth is held at its cap (using AUTO_PINNED of it),
the cap goes up one CPU, at most once per AUTO_UP_S, until there's none.

Requests (JSON): {"cmd": "get"} or {"cmd": "set", "cpus": N, null or "auto"}. Answer: {"ok", "mode" ("off" |
"manual" | "auto"), "cpus" (the cap now, null: none), "applied", "cgroup", "earth", "total" (% of the machine),
"earthCpus" (CPUs BeamNG.Earth used), "moved", "error"}. Started by dev/earth.sh; also runs on its own. Exits once BeamNG.Earth has been gone for a
while, or when another copy already listens.
"""
import json
import os
import socket
import sys
import math
import time
from collections import deque

PORT = 51919
POLL_S = 0.5              # usage sampled this often (AUTO)
ENFORCE_S = 2             # the cgroup found and the cap written again this often
AUTO_HIGH_PCT = 90        # AUTO: total CPU usage above this...
AUTO_HIGH_SHARE = 0.25    # ...in more than this share of the samples...
AUTO_WINDOW_S = 5         # ...of the last this long: one CPU less, at most once per window
AUTO_LOW_PCT = 75         # at or above this in no more than...
AUTO_LOW_SHARE = 0.25     # ...this share of the samples...
AUTO_UP_S = 30            # ...of the last this long, BeamNG.Earth held at its cap: one CPU more, at most once per this
AUTO_PINNED = 0.9         # "held at its cap": using at least this share of it
AUTO_MIN_CPUS = 2
GONE_EXIT_S = 60          # BeamNG.Earth seen, then gone this long: exit
NEVER_SEEN_EXIT_S = 600   # never seen in this long: exit
CG_ROOT = "/sys/fs/cgroup"
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "beamng-flight-dev", "cpucap")


def log(msg):
    print(time.strftime("%H:%M:%S") + " cpucap: " + msg, flush=True)


def load_mode():
    """None (no cap), a number of CPUs, or the string auto"""
    try:
        with open(STATE) as f:
            v = f.read().strip()
        return "auto" if v == "auto" else int(v) if v else None
    except (OSError, ValueError):
        return None


def save_mode(mode):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        f.write("" if mode is None else str(mode))


def cpu_times():
    """(busy, total) jiffies of the whole machine"""
    with open("/proc/stat") as f:
        v = [int(x) for x in f.readline().split()[1:]]
    idle = v[3] + (v[4] if len(v) > 4 else 0)   # idle + iowait
    return sum(v) - idle, sum(v)


def cg_usage_us(cg):
    try:
        with open(os.path.join(cg, "cpu.stat")) as f:
            for line in f:
                if line.startswith("usage_usec"):
                    return int(line.split()[1])
    except OSError:
        pass
    return None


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
    """apply the cap; the answer for the game (and "cg": the cgroup's path)"""
    out = {"ok": False, "cpus": cpus, "applied": None, "cgroup": None, "cg": None, "earth": False, "moved": [], "error": None}
    earth, game, helpers = find()
    if not earth:
        out["error"] = "BeamNG.Earth's server isn't running"
        return out
    out["earth"] = True
    try:
        cg = cgroup_of(earth)
        out["cgroup"], out["cg"] = os.path.relpath(cg, CG_ROOT), cg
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


class Auto:
    """AUTO: the cap from the machine's CPU usage (see the top of the file)"""

    def __init__(self):
        self.n = AUTO_WINDOW_S / POLL_S
        self.samples = deque(maxlen=int(round(self.n)))   # (total %, BeamNG.Earth's CPUs)
        self.long = deque(maxlen=int(round(AUTO_UP_S / POLL_S)))   # total % over the scale-up window
        self.cpus = None            # the cap now; None: none
        self.changed = time.monotonic()

    def reset(self):
        self.samples.clear()
        self.long.clear()
        self.cpus = None
        self.changed = time.monotonic()

    def step(self, total, earth, now):
        """one sample; True when the cap changed"""
        if total is None:
            return False
        self.samples.append((total, earth or 0.0))
        self.long.append(total)
        ncpu = os.cpu_count() or 64
        high = sum(1 for t, _ in self.samples if t > AUTO_HIGH_PCT)
        if (len(self.samples) == self.samples.maxlen and high > AUTO_HIGH_SHARE * len(self.samples)
                and now - self.changed >= AUTO_WINDOW_S):
            used = sum(e for _, e in self.samples) / len(self.samples)
            cur = self.cpus if self.cpus is not None else ncpu
            new = max(AUTO_MIN_CPUS, min(cur, math.ceil(used)) - 1)
            if new != self.cpus:
                log(f"auto: CPU above {AUTO_HIGH_PCT}% in {high} of the last {len(self.samples)} samples ({AUTO_WINDOW_S} s; BeamNG.Earth {used:.1f} CPUs): cap {self.cpus} -> {new}")
                self.cpus, self.changed = new, now
                return True
        busy = sum(1 for t in self.long if t >= AUTO_LOW_PCT)
        if (self.cpus is not None and len(self.long) == self.long.maxlen and busy <= AUTO_LOW_SHARE * len(self.long)
                and now - self.changed >= AUTO_UP_S and (earth or 0) >= AUTO_PINNED * self.cpus):
            new = self.cpus + 1 if self.cpus + 1 < ncpu else None
            log(f"auto: CPU at or above {AUTO_LOW_PCT}% in only {busy} of the last {len(self.long)} samples ({AUTO_UP_S} s) with BeamNG.Earth at its cap: cap {self.cpus} -> {new}")
            self.cpus, self.changed = new, now
            return True
        return False


def main():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind(("127.0.0.1", PORT))
    except OSError:
        log(f"another copy listens on 127.0.0.1:{PORT}; exiting")
        return 0
    mode = load_mode()
    auto = Auto()
    log(f"listening on 127.0.0.1:{PORT}; cap: {mode if mode is not None else 'none'}")
    started = time.monotonic()
    seen = None   # last time BeamNG.Earth was running
    last = enforce(None if mode == "auto" else mode)
    enforced = started
    prev_cpu, prev_cg, prev_t = cpu_times(), None, started
    total = earth_cpus = None
    next_poll = started + POLL_S
    while True:
        sock.settimeout(max(0.01, next_poll - time.monotonic()))
        try:
            data, addr = sock.recvfrom(4096)
        except socket.timeout:
            data = addr = None
        now = time.monotonic()
        force = False
        if data:
            try:
                req = json.loads(data)
                if req.get("cmd") == "set":
                    v = req.get("cpus")
                    mode = "auto" if v == "auto" else None if v is None else max(1, min(os.cpu_count() or 64, int(v)))
                    save_mode(mode)
                    auto.reset()
                    force = True
                    log(f"mode set to {mode if mode is not None else 'no cap'}")
            except (ValueError, TypeError, AttributeError) as e:
                sock.sendto(json.dumps({"ok": False, "error": "bad request: " + str(e)}).encode(), addr)
                continue
        if now >= next_poll:   # usage: the machine, and BeamNG.Earth's cgroup
            next_poll = now + POLL_S
            cpu = cpu_times()
            dt_all = cpu[1] - prev_cpu[1]
            total = 100.0 * (cpu[0] - prev_cpu[0]) / dt_all if dt_all > 0 else None
            prev_cpu = cpu
            cg_us = cg_usage_us(last["cg"]) if last.get("cg") else None
            earth_cpus = ((cg_us - prev_cg) / 1e6 / (now - prev_t)) if cg_us is not None and prev_cg is not None else None
            prev_cg, prev_t = cg_us, now
            if mode == "auto" and auto.step(total, earth_cpus, now):
                force = True
        if force or now - enforced >= ENFORCE_S:
            last = enforce(auto.cpus if mode == "auto" else mode)
            enforced = now
            if last["earth"]:
                seen = now
        if addr:
            reply = {k: v for k, v in last.items() if k != "cg"}
            reply.update(mode="auto" if mode == "auto" else "off" if mode is None else "manual",
                         total=total, earthCpus=earth_cpus)
            sock.sendto(json.dumps(reply).encode(), addr)
        if (seen and now - seen > GONE_EXIT_S) or (not seen and now - started > NEVER_SEEN_EXIT_S):
            log("BeamNG.Earth is gone; exiting")
            return 0


if __name__ == "__main__":
    sys.exit(main())
