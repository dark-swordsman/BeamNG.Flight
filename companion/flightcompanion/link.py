"""The game's connection: JSON lines both ways, the hello, and which connection is the game's.

Only a connection that says hello becomes the game's (a new one replaces the old); a stray connection to the port
changes nothing. Messages from the game's connection go to every service.
"""

import json
import threading

from .common import PROTO, VERSION, log

MAX_LINE = 1 << 20   # a line from the game longer than this ends the connection (the game never sends one)


class Link:
    """One connection: send() from any thread."""

    def __init__(self, conn, addr):
        self.conn, self.addr = conn, addr
        self.lock = threading.Lock()
        self.open = True

    def send(self, msg):
        data = (json.dumps(msg, separators=(",", ":")) + "\n").encode("utf-8")
        with self.lock:
            if not self.open:
                return False
            try:
                self.conn.sendall(data)
                return True
            except OSError as e:
                log("W", f"game link: send failed: {e}")
                self.close()
                return False

    def log(self, level, msg):
        """Into the companion's log and the game's (beamng.log, tagged as the companion's)."""
        log(level, msg)
        self.send({"t": "log", "level": level, "msg": msg})

    def close(self):
        self.open = False
        try:
            self.conn.close()
        except OSError:
            pass


_game = {"link": None}   # the game's connection: the last one that said hello
_game_lock = threading.Lock()


def _hello(link, msg, services):
    log("I", f"game says hello: mod {msg.get('mod')}, protocol {msg.get('proto')}")
    with _game_lock:
        old, _game["link"] = _game["link"], link
    if old and old is not link:
        log("I", "a new game connection replaces the old one")
        old.close()
    link.send({"t": "hello", "proto": PROTO, "version": VERSION, "services": [s.name for s in services]})
    for s in services:
        s.connected(link)


def serve_link(link, services):
    """Read one connection until it closes (its own thread)."""
    log("I", "game connected")
    buf = b""
    try:
        while link.open:
            chunk = link.conn.recv(65536)
            if not chunk:
                break
            buf += chunk
            if len(buf) > MAX_LINE and b"\n" not in buf:
                log("E", "game link: a line too long, closing")
                break
            *lines, buf = buf.split(b"\n")
            for line in lines:
                if not line.strip():
                    continue
                try:
                    msg = json.loads(line.decode("utf-8"))
                except ValueError:
                    log("W", f"game link: not JSON: {line[:120]!r}")
                    continue
                if not isinstance(msg, dict):
                    continue
                if msg.get("t") == "hello":
                    _hello(link, msg, services)
                elif _game["link"] is link:
                    for s in services:
                        try:
                            s.on_message(msg)
                        except Exception as e:   # (a service's bug never ends the link)
                            link.log("E", f"{s.name}: handling {msg.get('t')!r}: {type(e).__name__}: {e}")
    except OSError as e:
        log("W", f"game link: {e}")
    link.close()
    log("I", "game disconnected")
