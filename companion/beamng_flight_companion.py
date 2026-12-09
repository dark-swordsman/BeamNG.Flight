#!/usr/bin/env python3
"""BeamNG.Flight companion: a program beside the game for what the game's Lua can't do (reach the internet).

A BeamNG.Earth companion add-on (docs/feature-specs/companion.md, #107): installed and started from BeamNG.Earth's
Add-ons page and run by BeamNG.Earth's own Python (standard library only). BeamNG.Flight's game code connects to it on
127.0.0.1 and they talk in JSON lines (one object per line, "t" its type).

What it does, in plain words:
- Listens on 127.0.0.1 (port 51930), never on the network. One game at a time: a new connection replaces the old.
- METAR service: the game sends the plane's place ("pose") every few seconds. The companion fetches the real weather
  reports (METARs) of every station in a box around the plane from aviationweather.gov, every 5 minutes, and at once
  when the plane nears the box's edge or jumps (a teleport), and sends them to the game, tidied into one form.
  Requests are at least 10 s apart whatever happens, well inside the site's limit (100 a minute).
- Features to come (D-ATIS, flight plans, ...) are services like the METAR one: one script for all of them.

Run by hand for development:  python3 companion/beamng_flight_companion.py [--port N]
Its output (what it fetched, errors) goes to the console, or to run.log beside it when BeamNG.Earth runs it.
"""

import argparse
import gzip
import json
import math
import re
import socket
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION = "dev"   # (tools/release.sh writes the release's version here)
PROTO = 1         # the line protocol's version; the game refuses another one with a reason
PORT = 51930
HOME = "https://github.com/dark-swordsman/BeamNG.Flight"
USER_AGENT = f"BeamNG.Flight-companion/{VERSION} (+{HOME})"   # (the site asks for a custom user agent)
MAX_LINE = 1 << 20  # a line from the game longer than this ends the connection (the game never sends one)


def log(level, msg):
    print(f"{time.strftime('%H:%M:%S')} {level} {msg}", flush=True)


# ---- the link to the game ----------------------------------------------------------------------------------------

class Link:
    """The game's connection: send() from any thread; lines in go to the services."""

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
        """Also into the game's log (beamng.log), tagged as the companion's."""
        log(level, msg)
        self.send({"t": "log", "level": level, "msg": msg})

    def close(self):
        self.open = False
        try:
            self.conn.close()
        except OSError:
            pass


# ---- METARs --------------------------------------------------------------------------------------------------------

METAR_URL = "https://aviationweather.gov/api/data/metar"
REFRESH_S = 300        # fetch the box again this often (METARs come hourly, specials any time; dark, 2026-12-09)
MIN_GAP_S = 10         # never two requests closer than this
RETRY_S = 60           # after a failed fetch
BOX_HALF_DEG = 1.5     # the box: +-1.5 deg of latitude (90 NM), as wide in distance
RECENTRE_NM = 30       # fetch a new box when the plane is this far from the box's centre (keeps 60 NM covered)
TIMEOUT_S = 20


def _num(v):
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


def _vis(v):
    """Visibility in statute miles and whether it's "that or more" ("10+", "6+"); numbers or strings like "1 1/4"."""
    if v is None:
        return None, False
    if isinstance(v, (int, float)):
        return float(v), False
    s = str(v).strip()
    plus = s.endswith("+")
    s = s.rstrip("+").strip()
    total = 0.0
    try:
        for part in s.split():   # ("1 1/4": a whole and a fraction)
            if "/" in part:
                a, b = part.split("/", 1)
                total += float(a) / float(b)
            else:
                total += float(part)
    except (ValueError, ZeroDivisionError):
        return None, False
    return total, plus


def tidy(r):
    """One report from the API's JSON into the protocol's form (docs/feature-specs/companion.md)."""
    out = {"id": r.get("icaoId"), "name": r.get("name"), "lat": _num(r.get("lat")), "lon": _num(r.get("lon")),
           "elevM": _num(r.get("elev")), "time": r.get("obsTime"), "kind": r.get("metarType"), "raw": r.get("rawOb"),
           "tempC": _num(r.get("temp")), "dewC": _num(r.get("dewp")), "altimHpa": _num(r.get("altim")),
           "windKt": _num(r.get("wspd")), "gustKt": _num(r.get("wgst"))}
    wd = r.get("wdir")
    if isinstance(wd, str) and wd.upper() == "VRB":
        out["windVrb"] = True
    else:
        out["windDir"] = _num(wd)
    m = re.search(r"\s(\d{3})V(\d{3})\s", " " + (r.get("rawOb") or "") + " ")   # (varying: "250V020", only in the text)
    if m:
        out["windFrom"], out["windTo"] = float(m.group(1)), float(m.group(2))
    out["visSm"], plus = _vis(r.get("visib"))
    if plus:
        out["visPlus"] = True
    if r.get("cover") == "CAVOK":
        out["cavok"] = True
    if r.get("wxString"):
        out["wx"] = r["wxString"]
    clouds = []
    for c in r.get("clouds") or []:
        if isinstance(c, dict) and c.get("cover"):
            clouds.append({"cover": c["cover"], "baseFt": _num(c.get("base"))})
    clouds.sort(key=lambda c: c["baseFt"] if c["baseFt"] is not None else 1e9)
    out["clouds"] = clouds
    return {k: v for k, v in out.items() if v is not None}


def nm_between(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * 3440.065 * math.asin(min(1.0, math.sqrt(a)))


def box_around(lat, lon):
    half_lon = min(179.0, BOX_HALF_DEG / max(0.05, math.cos(math.radians(lat))))
    s, n = max(-90.0, lat - BOX_HALF_DEG), min(90.0, lat + BOX_HALF_DEG)
    w, e = lon - half_lon, lon + half_lon
    return [round(s, 3), round(w, 3), round(n, 3), round(e, 3)]


def fetch_box(box):
    """The METARs in box [s, w, n, e] (longitudes may pass +-180: asked as two boxes then)."""
    s, w, n, e = box
    parts = []
    if w < -180:
        parts = [[s, w + 360, n, 180], [s, -180, n, e]]
    elif e > 180:
        parts = [[s, w, n, 180], [s, -180, n, e - 360]]
    else:
        parts = [box]
    reports = []
    for i, (ps, pw, pn, pe) in enumerate(parts):
        if i:
            time.sleep(MIN_GAP_S)
        q = urllib.parse.urlencode({"bbox": f"{ps},{pw},{pn},{pe}", "format": "json"})
        req = urllib.request.Request(f"{METAR_URL}?{q}",
                                     headers={"User-Agent": USER_AGENT, "Accept-Encoding": "gzip"})
        with urllib.request.urlopen(req, timeout=TIMEOUT_S) as resp:
            if resp.status == 204:   # (a valid request with nothing in it: open sea)
                continue
            body = resp.read()
            if resp.headers.get("Content-Encoding") == "gzip":
                body = gzip.decompress(body)
        data = json.loads(body.decode("utf-8")) if body.strip() else []
        if not isinstance(data, list):
            raise ValueError(f"unexpected answer: {str(data)[:200]}")
        if len(data) >= 400:
            log("W", "metar: 400 reports, the API's maximum: the box may be missing some")
        reports += [tidy(r) for r in data if isinstance(r, dict) and r.get("icaoId")]
    return reports


class MetarService:
    """Keeps the box around the plane and its METARs fresh; sends them to the game."""

    name = "metar"

    def __init__(self):
        self.cv = threading.Condition()
        self.link = None
        self.pose = None       # (lat, lon) the game last sent
        self.box = None        # [s, w, n, e] fetched last, and its centre
        self.centre = None
        self.last = None       # the last good message, sent again to a game that connects
        self.next_at = 0.0     # when the box is due again
        self.last_request = -1e9
        threading.Thread(target=self.run, name="metar", daemon=True).start()

    def connected(self, link):
        with self.cv:
            self.link = link
            if self.last:
                link.send(self.last)

    def on_message(self, msg):
        if msg.get("t") != "pose":
            return
        lat, lon = _num(msg.get("lat")), _num(msg.get("lon"))
        if lat is None or lon is None or not (-90 <= lat <= 90 and -180 <= lon <= 180):
            return
        with self.cv:
            self.pose = (lat, lon)
            if self.centre is None or nm_between(lat, lon, *self.centre) > RECENTRE_NM:
                self.next_at = 0.0   # (a new box at once, or as soon as the gap allows)
            self.cv.notify()

    def due(self):
        if self.pose is None:
            return None
        now = time.monotonic()
        return max(self.next_at, self.last_request + MIN_GAP_S) - now

    def run(self):
        while True:
            with self.cv:
                wait = self.due()
                while wait is None or wait > 0:   # (each pass waits for a pose or the time: no busy loop)
                    self.cv.wait(timeout=None if wait is None else wait)
                    wait = self.due()
                lat, lon = self.pose
                moved = self.centre is None or nm_between(lat, lon, *self.centre) > RECENTRE_NM
                box = box_around(lat, lon) if moved else self.box
                centre = (lat, lon) if moved else self.centre
                self.last_request = time.monotonic()
            try:
                reports = fetch_box(box)
                msg = {"t": "metar", "box": box, "fetched": int(time.time()), "reports": reports}
                log("I", f"metar: {len(reports)} reports in {box}")
                with self.cv:
                    self.box, self.centre, self.last = box, centre, msg
                    self.next_at = time.monotonic() + REFRESH_S
                    link = self.link
                if link:
                    link.send(msg)
            except (urllib.error.URLError, OSError, ValueError) as e:
                why = f"HTTP {e.code}" if isinstance(e, urllib.error.HTTPError) else str(getattr(e, "reason", e))
                with self.cv:
                    self.next_at = time.monotonic() + RETRY_S
                    link = self.link
                log("E", f"metar: fetching {box} failed: {why}")
                if link:
                    link.send({"t": "metar", "error": f"aviationweather.gov: {why}"})


# ---- the server ----------------------------------------------------------------------------------------------------

def serve(port):
    services = [MetarService()]
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        srv.bind(("127.0.0.1", port))
    except OSError as e:
        log("E", f"can't listen on 127.0.0.1:{port}: {e} (is it running already?)")
        sys.exit(1)
    srv.listen(2)
    log("I", f"BeamNG.Flight companion {VERSION} (protocol {PROTO}) on 127.0.0.1:{port}")
    while True:
        conn, addr = srv.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        threading.Thread(target=read_game, args=(Link(conn, addr), services), name="game", daemon=True).start()


_game = {"link": None}         # the game's connection: the last one that said hello
_game_lock = threading.Lock()


def read_game(link, services):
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
                    log("I", f"game says hello: mod {msg.get('mod')}, protocol {msg.get('proto')}")
                    with _game_lock:   # (only a connection that says hello takes over: a stray one changes nothing)
                        old, _game["link"] = _game["link"], link
                    if old and old is not link:
                        log("I", "a new game connection replaces the old one")
                        old.close()
                    link.send({"t": "hello", "proto": PROTO, "version": VERSION,
                               "services": [s.name for s in services]})
                    for s in services:
                        s.connected(link)
                    continue
                if _game["link"] is link:
                    for s in services:
                        s.on_message(msg)
    except OSError as e:
        log("W", f"game link: {e}")
    link.close()
    log("I", "game disconnected")


def main():
    ap = argparse.ArgumentParser(description="BeamNG.Flight companion (a BeamNG.Earth add-on)")
    ap.add_argument("--port", type=int, default=PORT)
    args = ap.parse_args()
    try:
        serve(args.port)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
