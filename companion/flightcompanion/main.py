"""The companion's entry: the services and the server.

Listens on 127.0.0.1 only (never the network); each connection is read in its own thread (link.serve_link). A new
feature is a service (service.py) added to make_services.
"""

import argparse
import socket
import sys
import threading

from .common import PORT, PROTO, VERSION, log
from .link import Link, serve_link
from .metar import MetarService
from .network import NetworkService
from .voice import VoiceService


def make_services():
    network = NetworkService()
    return [MetarService(), network, VoiceService(network)]   # (voice goes out through the network's socket)


def serve(port):
    services = make_services()
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        srv.bind(("127.0.0.1", port))
    except OSError as e:
        log("E", f"can't listen on 127.0.0.1:{port}: {e} (is it running already?)")
        sys.exit(1)
    srv.listen(2)
    log("I", f"BeamNG.Flight companion {VERSION} (protocol {PROTO}) on 127.0.0.1:{port}, services: "
             + ", ".join(s.name for s in services))
    while True:
        conn, addr = srv.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        threading.Thread(target=serve_link, args=(Link(conn, addr), services), name="game", daemon=True).start()


def main():
    ap = argparse.ArgumentParser(description="BeamNG.Flight companion (a BeamNG.Earth add-on)")
    ap.add_argument("--port", type=int, default=PORT)
    args = ap.parse_args()
    try:
        serve(args.port)
    except KeyboardInterrupt:
        pass
