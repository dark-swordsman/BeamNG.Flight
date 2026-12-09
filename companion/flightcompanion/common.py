"""What every part of the companion shares: its version, the protocol's, the port, the log."""

import time

VERSION = "dev"   # (tools/build_companion.py writes the release's version here)
PROTO = 1         # the line protocol's version (docs/feature-specs/companion.md); the game refuses another one
PORT = 51930
HOME = "https://github.com/dark-swordsman/BeamNG.Flight"
USER_AGENT = f"BeamNG.Flight-companion/{VERSION} (+{HOME})"   # (sources such as aviationweather.gov ask for one)


def log(level, msg):
    """To the console, or run.log beside the installed file when BeamNG.Earth runs it."""
    print(f"{time.strftime('%H:%M:%S')} {level} {msg}", flush=True)
