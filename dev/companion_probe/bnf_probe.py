#!/usr/bin/env python3
"""BeamNG.Flight companion probe (development only, never released; #48).

Two jobs, to decide how the radio's audio gets in and out of the game through a BeamNG.Earth companion add-on
(a single Python file that BeamNG.Earth runs with its own bundled Python; docs/QUIRKS.md):

1. Report what that Python has: its version, the standard modules a voice companion would lean on (ctypes for the
   sound card, audioop for mu-law, ssl / urllib for METAR), and which sound libraries / tools ctypes or subprocess
   could reach on this system. Printed at start (BeamNG.Earth puts it in the add-on's run.log).
2. Serve a TCP benchmark on 127.0.0.1:51920 for the dev mod's beamngFlightDev_bench (game Lua, LuaSocket):
   Lua connects and sends one command per line; the answers:
     info            -> one JSON line: the report from 1
     down <seconds>  -> raw bytes as fast as possible for that long, then nothing (Lua counts what arrives)
     up <bytes>      -> reads that many raw bytes from Lua, then answers "up <bytes> <seconds>"
     ping <token>    -> "pong <token>" (round trip, in game frames)
     bye             -> closes

Run by hand (system Python) or from BeamNG.Earth's Add-ons page via its local list (dev/companion_probe/README.md).
"""
import importlib
import json
import os
import platform
import shutil
import socket
import sys
import time

PORT = 51920
CHUNK = 64 * 1024
MAX_DOWN_S = 30          # a down phase never runs longer than this, whatever Lua asks
MAX_UP_BYTES = 512 << 20


def report():
    mods = {}
    for name in ('ctypes', 'audioop', 'ssl', 'urllib.request', 'certifi', 'asyncio', 'threading', 'select',
                 'selectors', 'subprocess', 'wave', 'array', 'zlib', 'struct', 'json', 'sqlite3', 'queue'):
        try:
            m = importlib.import_module(name)
            mods[name] = getattr(m, '__version__', True)
        except Exception as e:  # report every failure, whatever it is
            mods[name] = 'missing: %s' % type(e).__name__
    libs = {}
    try:
        import ctypes
        import ctypes.util
        names = ['winmm'] if os.name == 'nt' else ['pulse-simple', 'pulse', 'asound', 'pipewire-0.3', 'opus']
        for n in names:
            path = ctypes.util.find_library(n)
            ok = False
            if path or os.name == 'nt':
                try:
                    (ctypes.WinDLL if os.name == 'nt' else ctypes.CDLL)(path or n)
                    ok = True
                except OSError:
                    pass
            libs[n] = {'found': path, 'loads': ok}
    except Exception as e:
        libs['error'] = repr(e)
    tools = {t: shutil.which(t) is not None for t in ('pw-record', 'pw-cat', 'parec', 'pacat', 'arecord', 'ffmpeg')}
    return {
        'python': sys.version.split()[0], 'implementation': platform.python_implementation(),
        'executable_is_frozen': bool(getattr(sys, 'frozen', False)), 'platform': sys.platform,
        'machine': platform.machine(), 'modules': mods, 'libs': libs, 'tools': tools,
        'feed': bool(os.environ.get('BNE_FEED')),
    }


def recv_line(conn, buf):
    """One line from conn; buf holds what came after it. Lines are short commands: capped at 1 KB."""
    for _ in range(4096):  # bounded: each pass reads at least one byte or returns
        i = buf.find(b'\n')
        if i >= 0:
            return buf[:i].decode('ascii', 'replace').strip(), buf[i + 1:]
        if len(buf) > 1024:
            raise ValueError('line too long')
        d = conn.recv(4096)
        if not d:
            return None, buf
        buf += d
    raise ValueError('no line')


def serve(conn):
    buf = b''
    filler = bytes(range(256)) * (CHUNK // 256)
    for _ in range(100000):  # bounded: one command per pass
        line, buf = recv_line(conn, buf)
        if line is None or line == 'bye':
            return
        cmd, _, arg = line.partition(' ')
        if cmd == 'info':
            conn.sendall((json.dumps(report()) + '\n').encode())
        elif cmd == 'down':
            secs = min(float(arg or 5), MAX_DOWN_S)
            end = time.perf_counter() + secs
            sent = 0
            while time.perf_counter() < end:  # bounded by the clock (at most MAX_DOWN_S)
                conn.sendall(filler)
                sent += len(filler)
            print('down: sent %.1f MB in %.1f s' % (sent / 1e6, secs), flush=True)
        elif cmd == 'up':
            want = min(int(arg or 0), MAX_UP_BYTES)
            got = len(buf)
            buf = b''
            t0 = time.perf_counter()
            while got < want:  # every pass reads more bytes toward want, or ends on a closed socket
                d = conn.recv(CHUNK)
                if not d:
                    return
                got += len(d)
            dt = time.perf_counter() - t0
            extra = got - want  # a command may have followed the bytes in the same read: not expected, dropped
            conn.sendall(('up %d %.4f\n' % (want, dt)).encode())
            print('up: got %.1f MB in %.2f s%s' % (want / 1e6, dt, ' (+%d stray)' % extra if extra else ''), flush=True)
        elif cmd == 'ping':
            conn.sendall(('pong %s\n' % arg).encode())
        else:
            conn.sendall(('error unknown command %s\n' % cmd).encode())


def main():
    print('BeamNG.Flight companion probe')
    print(json.dumps(report(), indent=1), flush=True)
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(('127.0.0.1', PORT))
    srv.listen(1)
    print('listening on 127.0.0.1:%d' % PORT, flush=True)
    for _ in range(1000):  # bounded: at most 1000 sessions, then it ends
        conn, _ = srv.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        print('game connected', flush=True)
        try:
            serve(conn)
        except Exception as e:
            print('session ended: %r' % e, flush=True)
        finally:
            conn.close()
        print('game disconnected', flush=True)


if __name__ == '__main__':
    main()
