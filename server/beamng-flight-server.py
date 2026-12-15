#!/usr/bin/env python3
"""BeamNG.Flight server: the meeting point of the flight network (#151, docs/feature-specs/network.md).

A small relay anyone can run (beside a BeamNG.Earth or BeamMP server, or alone for friends); the BeamNG.Flight
project hosts none. Players' companions send it their state over UDP; it passes each one on to every other player.
It keeps nothing but who is connected, and knows nothing of the game: what's in a state is the players' business.

How it works, in plain words:
- A player's companion sends {"t": "state", "proto": 1, "name": ..., "s": {...}} about once a second (whole, not
  changes: a lost datagram costs nothing). The first one makes it a player, with a number (id) for as long as it
  stays; every one is answered with {"t": "here", "id", "players"} so the companion knows the server is there.
- Each state goes to every other player as {"t": "state", "id", "name", "s"}.
- A player not heard from for DROP_S, or who sends {"t": "bye"}, is gone: everyone gets {"t": "gone", "id"}.
- A different protocol version, a full server or a datagram that isn't ours is answered with {"t": "refused",
  "reason"} (ours) or ignored.
- No accounts or checks yet (dark, 2026-12-15: features first): names are what players set.

Standard library only, Python 3.8 or newer. Run: python3 beamng-flight-server.py [--port 51940] [--max 64]
"""

import argparse
import json
import socket
import time

VERSION = "dev"
PROTO = 1
PORT = 51940
DROP_S = 10          # a player not heard from this long is gone (they send every second)
MAX_DATAGRAM = 1200  # bytes; a state is ~200 (kept under a typical internet path's MTU)
NAME_MAX = 32


def log(level, msg):
    print(f"{time.strftime('%H:%M:%S')} {level} {msg}", flush=True)


def encode(msg):
    return json.dumps(msg, separators=(",", ":")).encode("utf-8")


class Server:
    def __init__(self, sock, max_players):
        self.sock, self.max = sock, max_players
        self.players = {}   # (host, port) -> {"id", "name", "seen"}
        self.next_id = 1

    def send(self, addr, msg):
        try:
            self.sock.sendto(encode(msg), addr)
        except OSError as e:
            log("W", f"send to {addr[0]}:{addr[1]} failed: {e}")

    def gone(self, addr, why):
        p = self.players.pop(addr, None)
        if not p:
            return
        log("I", f"{p['name']} (#{p['id']}, {addr[0]}:{addr[1]}) left: {why}; {len(self.players)} connected")
        for other in self.players:
            self.send(other, {"t": "gone", "id": p["id"]})

    def on_datagram(self, data, addr):
        try:
            msg = json.loads(data.decode("utf-8"))
        except ValueError:
            return   # (not ours)
        if not isinstance(msg, dict):
            return
        t = msg.get("t")
        if t == "bye":
            self.gone(addr, "said bye")
            return
        if t != "state":
            return
        if msg.get("proto") != PROTO:
            self.send(addr, {"t": "refused", "proto": PROTO, "version": VERSION,
                             "reason": f"this server speaks protocol {PROTO}, you {msg.get('proto')}"})
            return
        s = msg.get("s")
        if not isinstance(s, dict):
            return
        name = str(msg.get("name") or "")[:NAME_MAX].strip() or "player"
        p = self.players.get(addr)
        if not p:
            if len(self.players) >= self.max:
                self.send(addr, {"t": "refused", "proto": PROTO, "version": VERSION,
                                 "reason": f"server full ({self.max} players)"})
                return
            p = {"id": self.next_id, "name": name}
            self.next_id += 1
            self.players[addr] = p
            log("I", f"{name} (#{p['id']}, {addr[0]}:{addr[1]}) joined; {len(self.players)} connected")
        elif p["name"] != name:
            log("I", f"#{p['id']} is now called {name}")
            p["name"] = name
        p["seen"] = time.monotonic()
        self.send(addr, {"t": "here", "id": p["id"], "players": len(self.players), "proto": PROTO, "version": VERSION})
        out = encode({"t": "state", "id": p["id"], "name": name, "s": s})
        for other in self.players:
            if other != addr:
                try:
                    self.sock.sendto(out, other)
                except OSError as e:
                    log("W", f"send to {other[0]}:{other[1]} failed: {e}")

    def sweep(self):
        now = time.monotonic()
        for addr in [a for a, p in self.players.items() if now - p["seen"] > DROP_S]:
            self.gone(addr, f"not heard from for {DROP_S} s")


def main():
    ap = argparse.ArgumentParser(description="BeamNG.Flight server: the flight network's relay")
    ap.add_argument("--host", default="0.0.0.0", help="address to listen on (default: all)")
    ap.add_argument("--port", type=int, default=PORT, help=f"UDP port (default {PORT})")
    ap.add_argument("--max", type=int, default=64, help="most players at once (default 64)")
    args = ap.parse_args()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind((args.host, args.port))
    sock.settimeout(1.0)
    srv = Server(sock, args.max)
    log("I", f"BeamNG.Flight server {VERSION} (protocol {PROTO}) on UDP {args.host}:{args.port}, up to {args.max} players")
    last_sweep = time.monotonic()
    try:
        while True:   # (the server's life: each pass waits at most 1 s for a datagram)
            try:
                data, addr = sock.recvfrom(MAX_DATAGRAM + 1)
                if len(data) <= MAX_DATAGRAM:
                    srv.on_datagram(data, addr)
            except socket.timeout:
                pass
            except ConnectionResetError:
                pass   # (Windows: an ICMP "port unreachable" from a player who left)
            if time.monotonic() - last_sweep >= 1:
                last_sweep = time.monotonic()
                srv.sweep()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
