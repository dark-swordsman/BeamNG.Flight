# Companion probe and audio-path benchmark (#48)

Development only. Answers two questions for the radio's audio (docs/feature-specs/atis.md, #48):
what a BeamNG.Earth companion add-on's Python can do, and how much data can move between a companion, game Lua and
the UI (Web Audio), at what cost per frame.

- `bnf_probe.py`: the companion side. Prints a report of its Python (modules, sound libraries, tools), then serves
  the benchmark on 127.0.0.1:51920. Commands in its docstring.
- `dev/beamng_flight_dev/lua/ge/extensions/beamngFlightDev/bench.lua` (`beamngFlightDev_bench`): the game side.

## Running it

1. Start the probe with BeamNG.Earth's own Python, as its Add-ons page would:
   `<BeamNG.Earth app> --run-addon dev/companion_probe/bnf_probe.py` (Linux: the AppImage). System Python works too,
   but only BeamNG.Earth's tells what players have. To try it from the Add-ons page itself, add an entry with
   `local: {file, tag}` to BeamNG.Earth's `<data>/addons/local.json` (BeamNG.Earth's docs/ADDONS.md, "The local list").
2. In game: `python3 dev/remote.py lua "extensions.load('beamngFlightDev_bench') return beamngFlightDev_bench.companion(2)"`
   (2 = ms of each frame Lua may spend reading or writing), then `beamngFlightDev_bench.ui()` (no companion needed).
3. Results: `beamng.log` (tag `beamngFlightDev`, `bench:`) and `beamngFlightDev_bench.results`.

## Results, 2026-12-08

BeamNG.drive 0.40.6.0.312033 (native Linux), BeamNG.Earth 1.11.3 (API 1.13). Game paused with vsync on: ~29 fps
(34.4 ms frames) for every run, the idle baseline included; per-frame figures hold at other frame rates, per-second
ones scale with them.

**BeamNG.Earth's Python** (`--run-addon`): CPython 3.12.16, frozen (a bundled build). Has `ctypes`, `ssl`,
`urllib.request`, `certifi`, `asyncio`, `threading`, `select`, `subprocess`, `array`, `struct`, `zlib`, `json`,
`sqlite3`. Missing: `audioop` and `wave` (stripped). Through ctypes it loaded this system's `libpulse-simple`,
`libpulse`, `libasound`, `libpipewire-0.3` and `libopus` (system libraries: not guaranteed on players' machines;
Windows has `winmm`). Recording tools on PATH here: `pw-record`, `parec`, `arecord`, `ffmpeg`.

**Companion <-> Lua** (TCP 127.0.0.1, LuaSocket non-blocking, Lua capped at 2 ms a frame):

| direction | throughput | Lua time a frame | frame time |
|---|---|---|---|
| companion -> Lua | 118 MB/s (590 MB in 5 s) | 1.5 ms | unchanged |
| Lua -> companion | 35 MB/s | 1.2 ms | unchanged |
| round trip (ping) | 2 frames (34 ms: one frame's wait each way) | | |

**Lua -> UI** (one message a frame, base64, decoded with `atob` on arrival; every message arrived, in order):

| bytes a frame | guihooks.trigger: Lua / UI ms | be:executeJS: Lua / UI ms | received | frame avg / max |
|---|---|---|---|---|
| 1 KB | 0.02 / 0.01 | 0.03 / 0.01 | 0.03 MB/s | 34.5 / 36.6 ms |
| 16 KB | 0.08 / 0.02 | 0.14 / 0.03 | 0.48 MB/s | 34.5 / 36 ms |
| 64 KB | 0.36 / 0.05 | 0.44 / 0.06 | 1.9 MB/s | 34.5 / 37 ms |
| 256 KB | 1.3 / 0.19 | 1.9 / 0.21 | 7.7 MB/s | 34.4 / 39 ms |
| 1 MB | 6.1 / 1.8 | 7.4 / 1.9 | 29 MB/s | 36.4 / 49-52 ms |

Cost grows with size, about 6 ms of Lua a MB (guihooks a little cheaper than executeJS); no ceiling reached at
1 MB a frame.

**UI -> Lua** (`bngApi.engineLua` with a base64 string, one call per `requestAnimationFrame`): only ~15 calls a
second arrived (29 in 2 s) at every size: the UI's animation frames run at about half the game's here. Lua decoding
(`mime.unb64`) ~3.9 ms a MB; 1 MB a call = 15.7 MB/s.

**For the radio**: one voice at 8 kHz 16-bit is 16 KB/s, ~550 bytes a frame at 29 fps: ~0.02 ms on each hop.
Every path has thousands of times that headroom. The latency that matters is the frame: about one frame per hop
(companion -> Lua -> UI ~2 frames, ~70 ms at 29 fps), plus whatever the jitter buffer holds.
