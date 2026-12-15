# Companion add-on (#107)

A program beside the game that does what game Lua can't: reach the internet (#28, docs/QUIRKS.md). It's a
BeamNG.Earth **companion add-on**: one Python file, installed and started from BeamNG.Earth's Add-ons page, run by
BeamNG.Earth's own Python (a frozen CPython 3.12 with the standard library: no pip packages). Our GE Lua talks to it
over TCP on 127.0.0.1. Status: first version 2026-12-09.

## Decided (dark, 2026-12-09)

- **One script** for every feature it takes on (METAR first; later D-ATIS, SimBrief #100, ...), each a small
  service inside it, not one add-on per feature.
- **METARs**: aviationweather.gov's data API (docs/references/weather.md), an **area query** around the plane every
  **5 minutes**, and at once when the plane nears the box's edge or teleports. Not the world cache file: 280 KB a fetch
  against 4-17 KB for the area (measured 2026-12-09), and the area query is well inside their rules.
- LATER: a level by airport size or type (e.g. big airports more often), only if it's ever needed.

## How it fits

```
aviationweather.gov --HTTPS--> companion (beamng-flight-companion.py, 127.0.0.1:51930)
                                   ^  |  one JSON object per line, UTF-8, both ways
                                   |  v
                          GE Lua: companion.lua (the link) -> metar.lua (the METAR store) -> ATIS (#61)
```

- The companion listens on 127.0.0.1 only (port 51930, `--port` to change it); one game at a time (a new
  connection that says hello replaces the old; one that doesn't changes nothing). Lua connects, retries every 5 s while it isn't there, and says why: "companion not running" is a
  normal state (`inactive`), not an error.
- The source is one module per part in `companion/flightcompanion/` (not a game folder: not in the zip; layout in its
  `__init__.py`). `tools/build_companion.py` packs them into the one file BeamNG.Earth installs,
  `beamng-flight-companion.py`, with the version written in; `tools/release.sh` attaches it to each GitHub release
  beside the zip. During development: `python3 companion/run.py` runs the source as it is (docs/TESTING.md).
- How the packed file works: each module's source is a string in it, and a small importer at its top serves them to
  Python's import system, so the modules keep their names and imports, and a traceback names the source file and line.
  Chosen over gluing the files end to end, which would mix their names.

## Distribution (open)

BeamNG.Earth's Add-ons page, as of 1.11.3 (its `server/addons.py`, read at the tag; not yet seen in game):
- **Add from GitHub** (a player pastes a repository) makes **one** entry per repository from its newest stable release:
  a game mod if it has any `.zip`, a companion only if it has a `.py` and no `.zip`. Our release has both, so pasting
  our repository installs the mod and ignores the companion.
- BeamNG.Earth's curated list and the local list key entries by id, so two entries can name the same repository (the
  mod's `.zip` and the companion's `.py`): what our local test entry does.
- So one release with both files stays (no second repository); the companion reaches players through BeamNG.Earth: a
  pull request so Add from GitHub gives both entries for such a release, or entries in its curated list. Asked for
  upstream as one add-on carrying both (TecnaGamer/BeamNG.Earth#1679, 2026-12-09); until then the companion is
  developed locally and reaches testers through the local list. Each release's notes carry the steps for that
  (`tools/release-notes-companion.md`, put in by `tools/release.sh`; delete it when #1679 lands: docs/RELEASING.md).

## Rules for companion code

- **Standard library only**: BeamNG.Earth's frozen CPython 3.12 (no pip packages; `audioop` and `wave` missing:
  docs/QUIRKS.md). Listen on 127.0.0.1 only.
- **One service per feature**, one module each (`service.py`: a name, `connected`, `on_message`, its work in
  `run_guarded`). A service never stops the others: the guard catches what it doesn't, reports to the game, and starts
  it again after 30 s; a message handler's error is reported and the link carries on.
- **Threads for waiting** (network, the game link): Python runs one thread's code at a time (the GIL, still in 3.12),
  but a thread waiting on the network lets the others run.
- **Processes for CPU work** (measured 2026-12-09, Linux, 16 cores: 4 jobs took 1.80 s in 4 threads, 0.49-0.79 s in 4
  processes): through one shared helper, to build when the first CPU-heavy service needs it, that keeps its workers
  running (starting one costs ~0.3 s: never one per job). Workers start with `multiprocessing`'s spawn, which every
  platform has, or fork as a Linux-only speed-up behind the same helper; the companion can also start itself again
  (`<BeamNG.Earth> --run-addon <its file> --worker`). Windows has only spawn and is untested: a Windows tester before
  anything relies on it.
- **Polite to sources**: a user agent (`common.USER_AGENT`), timeouts on every request, the source's rate limits kept
  with a margin, its rules in `docs/references/`, and every source and what is sent listed in the player guide's data
  and network chapter (`docs/guide/data.md`, AGENTS.md).
- **Protocol**: new message types and fields can be added freely (both sides ignore what they don't know); anything
  that breaks an old reader bumps `PROTO` on both sides.
- The companion runs in its own process, beside the game: its work never costs the game's frame, only the messages
  (docs/QUIRKS.md: ~1.5 ms a frame even flooding). Heavy work that the game must have anyway still needs a Lua
  fallback, since players may not run the companion.

## The protocol (version 1)

Each message is a JSON object on one line, with `t` its type. Unknown types are ignored both ways (a newer side can
add some), a different `proto` is refused by Lua with a reason ("update the companion" / "update the mod").

Lua -> companion:
- `{"t": "hello", "proto": 1, "mod": "<mod version>"}` on connecting.
- `{"t": "pose", "lat": .., "lon": ..}` the plane's place, every few seconds while BeamNG.Earth knows it.

Companion -> Lua:
- `{"t": "hello", "proto": 1, "version": "<companion version>", "services": ["metar"]}` in answer.
- `{"t": "metar", "box": [south, west, north, east], "fetched": <unix s>, "reports": [...]}` each time it has fetched
  (every 5 min, a new box); `{"t": "metar", "error": "..."}` when a fetch failed (the last reports stay valid).
- `{"t": "log", "level": "I"|"W"|"E", "msg": ".."}` things Lua should put in beamng.log.

The flight network's messages (`netServer`, `netState`, `voiceTx`; `netStatus`, `netPeer`, `netGone`, `netVoice`,
`voiceStatus`): `network.md`. The voice service (`voice.py`, `mic.py`) opens the default microphone only while push
to talk is held. Its
service sends UDP out to the Flight server the player set; it listens on no network port.

A report, tidied from the API's fields so the Lua side has one form (any field may be missing: `nil` in Lua):

| field | meaning |
|---|---|
| `id`, `name` | ICAO id, the station's name |
| `lat`, `lon`, `elevM` | where it is |
| `time` | observation time, unix seconds (UTC) |
| `kind` | `METAR` or `SPECI` (a special report between the hourly ones) |
| `raw` | the report as sent |
| `windDir`, `windKt`, `gustKt` | true degrees (missing when variable), knots; `windVrb` true when variable |
| `windFrom`, `windTo` | the direction varying between these (true degrees), e.g. 250V020 |
| `visSm`, `visPlus` | visibility in statute miles; `visPlus` true for "10+" / "6+" (that or more) |
| `cavok` | true for CAVOK (ceiling and visibility OK) |
| `wx` | present weather as in the report, e.g. `-RA BR` |
| `clouds` | `[{cover, baseFt}]` lowest first; cover FEW / SCT / BKN / OVC, or OVX (sky obscured: `baseFt` is the vertical visibility) |
| `tempC`, `dewC` | degrees C |
| `altimHpa` | altimeter setting (QNH), hPa |

## The area

A box 3° of latitude high, as wide in distance (3° / cos(lat) of longitude), centred on the plane: every station
within 90 NM. Fetched again when the plane is more than 30 NM from the box's centre, so the stations within 60 NM
(the farthest an ATIS reaches, AIM 4-1-13) are always in it. Requests at least 10 s apart whatever happens
(a teleport loop can't flood the API). An area holds 15-70 stations in busy places; the API returns 400 at most.
