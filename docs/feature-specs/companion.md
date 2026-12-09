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
- Shipped as a second asset of each GitHub release, `beamng-flight-companion.py`, stamped with the release's version
  (`tools/release.sh`). The source is `companion/beamng_flight_companion.py` (not a game folder: not in the zip).
- Players install it from BeamNG.Earth's Add-ons page once it's in BeamNG.Earth's list (an upstream entry; dark's
  call). Before that, and for development: BeamNG.Earth's local list (docs/TESTING.md), or run it by hand.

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
