"""The flight network (#151, docs/feature-specs/network.md): this player's link to a BeamNG.Flight server.

How it works, in plain words: the game tells this service which server to use ({"t": "netServer", "addr":
"host:port"}, "" for none) and sends its state now and then ({"t": "netState", "name", "s"}); each one goes to the
server over UDP as it is. What the server sends back goes to the game: the other players' states ({"t": "netPeer",
"id", "name", "s"}), a player gone ({"t": "netGone", "id"}), and how the link is ({"t": "netStatus", "state": "ok" /
"inactive" / "error", "reason", "id", "players"}). The server answers every state with "here"; no answer for
SILENT_S makes the link inactive ("no answer"), until one comes again. Changing the server says bye to the old one.
Voice (#155): our frames go out through send_bytes (voice.py); others' frames, binary datagrams starting with "V"
(server/voice.go), go to the game as {"t": "netVoice", "id", "khz", "seq", "codec", "d": the sound in base64}.
"""

import base64
import json
import struct
import socket
import threading
import time

from .common import log
from .service import Service

PROTO = 1              # the server protocol's version (server/relay.go)
DEFAULT_PORT = 51940
SILENT_S = 5           # no "here" from the server this long: the link is down
MAX_DATAGRAM = 1200
RESOLVE_EVERY_S = 30   # look the server's name up again this often (a dynamic address may change)
VOICE_HEADER = struct.Struct(">cBHII")   # 'V', codec, sequence, kHz, talker id (server/voice.go)


def _parse(addr):
    """("host", port) from "host", "host:port" or "[v6]:port"; None for none or nonsense."""
    addr = (addr or "").strip()
    if not addr:
        return None
    host, port = addr, DEFAULT_PORT
    if addr.startswith("["):
        host, _, rest = addr[1:].partition("]")
        if rest.startswith(":"):
            port = rest[1:]
    elif addr.count(":") == 1:
        host, port = addr.split(":")
    try:
        port = int(port)
    except ValueError:
        return None
    return (host, port) if host and 0 < port < 65536 else None


class NetworkService(Service):
    name = "network"

    def __init__(self):
        super().__init__()
        self.lock = threading.Lock()
        self.target = None      # ("host", port) the game asked for
        self.addr = None        # its resolved (ip, port)
        self.resolved_at = 0
        self.sock = None
        self.heard = 0          # time.monotonic() of the last "here"
        self.status = None      # last status sent to the game
        self.refused = None     # the server's reason for refusing us, until it answers again
        self.since = 0          # time.monotonic() the current server was set (its first answer may take a moment)
        self.wake = threading.Event()
        self.run_guarded(self.work)

    def connected(self, link):
        super().connected(link)
        self.status = None      # (the new game hears the link's state at once)
        self.wake.set()

    def set_status(self, state, reason=None, **extra):
        st = {"t": "netStatus", "state": state, "reason": reason, **extra}
        if st != self.status:
            if not self.status or (self.status["state"], self.status["reason"]) != (state, reason):
                log("I", f"network: {state}" + (f" ({reason})" if reason else ""))
            self.status = st
            self.send(st)

    def on_message(self, msg):
        t = msg.get("t")
        if t == "netServer":
            target = _parse(msg.get("addr"))
            with self.lock:
                if target != self.target:
                    if self.sock and self.addr:
                        self._send_raw({"t": "bye"})
                    self.target, self.addr, self.resolved_at, self.heard, self.refused = target, None, 0, 0, None
                    self.since = time.monotonic()
            self.wake.set()
        elif t == "netState":
            with self.lock:
                if self.sock and self.addr:
                    self._send_raw({"t": "state", "proto": PROTO, "name": msg.get("name"), "s": msg.get("s")})

    def send_bytes(self, data):
        """A datagram to the server as it is (voice frames); dropped while there's no server."""
        with self.lock:
            if self.sock and self.addr and self.heard:
                try:
                    self.sock.sendto(data, self.addr)
                except OSError as e:
                    log("W", f"network: send failed: {e}")

    def _send_raw(self, msg):
        try:
            self.sock.sendto(json.dumps(msg, separators=(",", ":")).encode("utf-8"), self.addr)
        except OSError as e:
            log("W", f"network: send failed: {e}")

    def work(self):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.settimeout(0.5)
        while True:   # (each pass waits at most 0.5 s for a datagram)
            with self.lock:
                target, addr = self.target, self.addr
            if not target:
                self.set_status("inactive", "no server set")
                self.wake.wait(1)
                self.wake.clear()
                continue
            now = time.monotonic()
            if not addr or now - self.resolved_at > RESOLVE_EVERY_S:
                try:
                    ip = socket.getaddrinfo(target[0], target[1], socket.AF_INET, socket.SOCK_DGRAM)[0][4]
                    with self.lock:
                        if self.target == target:
                            self.addr, self.resolved_at = ip, now
                except OSError as e:
                    self.set_status("error", f"can't find server {target[0]}: {e}")
                    self.wake.wait(5)
                    self.wake.clear()
                    continue
            try:
                data, frm = self.sock.recvfrom(MAX_DATAGRAM + 1)
            except socket.timeout:
                data = None
            except OSError as e:   # (Windows: "port unreachable" when no server listens there)
                data = None
                log("W", f"network: {e}")
            with self.lock:
                addr = self.addr
            if data and frm == addr:
                self.on_datagram(data)
            if self.heard and time.monotonic() - self.heard > SILENT_S:
                self.heard = 0
                self.send({"t": "netGone", "id": "all"})
            if self.refused:
                self.set_status("error", f"server refused: {self.refused}")
            elif not self.heard and time.monotonic() - self.since < SILENT_S:
                self.set_status("inactive", f"connecting to {target[0]}:{target[1]}")
            elif not self.heard:
                self.set_status("inactive", f"no answer from {target[0]}:{target[1]}")

    def on_datagram(self, data):
        if data[:1] == b"V":
            if len(data) > VOICE_HEADER.size:
                _, codec, seq, khz, talker = VOICE_HEADER.unpack_from(data)
                self.send({"t": "netVoice", "id": talker, "khz": khz, "seq": seq, "codec": codec,
                           "d": base64.b64encode(data[VOICE_HEADER.size:]).decode("ascii")})
            return
        try:
            msg = json.loads(data.decode("utf-8"))
        except ValueError:
            return
        if not isinstance(msg, dict):
            return
        t = msg.get("t")
        if t == "here":
            self.heard, self.refused = time.monotonic(), None
            self.set_status("ok", None, id=msg.get("id"), players=msg.get("players"), version=msg.get("version"))
        elif t == "state":
            self.send({"t": "netPeer", "id": msg.get("id"), "name": msg.get("name"), "s": msg.get("s")})
        elif t == "gone":
            self.send({"t": "netGone", "id": msg.get("id")})
        elif t == "refused":
            self.heard, self.refused = 0, str(msg.get("reason"))
