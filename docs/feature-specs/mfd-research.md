# MFD and flight deck: what real units do, and what we could do

Research for after milestone 3b (dark, 2026-12-04: "aim for realism, especially if we can make cheap choices now
that set us up for later"). What multi-function displays and their neighbours commonly offer, in generic avionics
terms (no product names, per `nav-unit.md`), checked against what the game and BeamNG.Earth can actually give us.
Not a spec: each item becomes an issue, and a spec when it starts.

Status: draft for dark to pick from. Issues: #32 (map layers, base map, terrain), #33 (sim time, data bar, clock), #34
(traffic), #35 (alerts), #36 (engine page), #37 (frequencies in the nav database).

## What we can reach (checked 2026-12-04)

| need | source | notes |
|---|---|---|
| position, track, ground speed, altitude | flight state (BeamNG.Earth `pose()`, our sources) | have it |
| sim date and time | `core_environment.getTimeOfDay()`: `time` (0..1, BeamNG's 0 = noon), `year`, `month`, `day`, observer `latitude` / `longitude`, `play`, `dayLength` | the game's clock, not the real one: it can be paused or fast. `core_solarTimeOfDay.getCivilOffsetHours(state)` gives the local offset (with a DST rule), so UTC and local both follow |
| sunrise / sunset | `core_solarTimeOfDay.getSolarTimeOfDayEvents(state)` | the game works them out already |
| base map tiles | BeamNG.Earth's world server writes map tiles as files into `/temp/beamngEarth/maptiles/` on request; its 2D map asks with `beamngEarth_settings.mapTiles(list)` (**internal**, not the API) | layers: satellite imagery, "terrain-light" (a hillshaded topo look), a transparent roads-and-names overlay. A canvas can draw them. Needs either that internal call (named, checked) or an API addition we ask TecnaGamer for |
| ground height anywhere | BeamNG.Earth API 1.13 `groundHeight` (in 1.11.0, #31); `be:getSurfaceHeightBelow` / `core_terrain.getTerrainHeight` (now the real land past the block, per their notes) | terrain alerting and terrain colouring; cost per sample unmeasured |
| wind | BeamNG.Earth `weather()`; the wind vector it sets (`core_environment` ground wind) | #24 (PFD wind arrow) |
| other aircraft | other vehicles in the scene (AI, BeamMP players are vehicles too); BeamNG.Earth's built-in live air traffic (1.11.0) | how Earth's traffic can be read: unchecked (#31) |
| engine and fuel | the plane's electrics (`rpm`, `fuel`, `fuelVolume`, `fuelCapacity`, temperatures...) | which ones each plane has: unchecked; plane profiles hold the differences |
| navaids, frequencies | OurAirports `navaids.csv`, `airport-frequencies.csv` (public domain) | #20 (navaids); frequencies not yet planned |

## Features, by how real units group them

### Always on screen: the data bar and clock

Most MFDs carry a strip of user-picked data fields along the top: GS, TRK, DTK (desired track), BRG, DIS, ETE, ETA,
XTK (cross-track), ALT, ESA (minimum safe altitude), fuel, and a clock (UTC and / or local). Plus a timer page: an up
/ down timer and a flight timer (starts on takeoff, stops on landing).

- Cheap: a field strip in the MFD's top bar, fields from a list in SETTINGS. Clock from the sim time above (UTC and
  local). Flight timer from "airborne" (ground speed above ~40 kt and off the ground, or the probe's wheel contact if
  it has one).
- Realism note: ETA in sim time, not real time. With the game's time paused or fast, ETA from the sim clock is what
  a real unit would show.

### The map: layers and overlays

Common, roughly in order of how often they're used:

- **Base map**: none (black / paper), topographic (hillshade, water, cities, roads), or satellite. Terrain shading
  *relative to the plane* (ground within ~100 ft / 1000 ft below: red / yellow) is the safety view.
- **Range ring**, **track vector** (a line ahead showing where you'll be in 1 / 2 / 5 min), **glide range**
  (engine-out reach), **fuel range ring**.
- **Aviation layers**: airports (have), runways (have), navaids (#20), airspace boundaries (no free global data in
  OurAirports; OpenAIP has some, licence to check), airways (no source).
- **Traffic**: other aircraft as symbols with relative altitude (+05 = 500 ft above) and a trend arrow.
- **Weather**: wind vector at the plane, METAR flags on airports (colour by flight category), radar mosaic (no source
  in game).
- **Declutter**: one softkey that steps through levels (we do it by range only).

### Pages

| page | what | data |
|---|---|---|
| NRST | airports (have); later navaids, frequencies | OurAirports |
| WPT / INFO | airport details (have); add frequencies, sunrise / sunset, METAR | OurAirports, game, BeamNG.Earth weather |
| FPL | flight plan (milestone 4) | ours |
| PROC | approaches (milestone 5) | synthetic |
| TERRAIN | terrain view around the plane, with alerting (a "pull up" caution) | ground height samples |
| TRAFFIC | traffic alone, relative altitudes, with alerts | other vehicles |
| ENGINE / SYSTEMS | gauges: RPM, fuel flow / quantity, temperatures; per plane | electrics, plane profiles |
| TRIP / UTILITY | timers, fuel planning (#21), flight log (#22), sunrise / sunset | ours, game |
| CHECKLISTS | per-plane lists | plane profiles |

### Alerts

Real units have one message area and a "message" softkey that flashes on a new advisory (airport data problem,
low fuel, terrain, traffic, autopilot off). Cheap now: one alert list in the flight state that every part can add
to (with a level: advisory / caution / warning), shown on the MFD and in the PFD's annunciation area. Today each part
reports its own way (the AP's `msg`, the airports' `reason`).

## Cheap choices now that set us up for later

1. **The map as an ordered list of named layers** (base, rings, runways, airports, route, traffic, plane, overlays),
   each on / off and drawn from the style object. New overlays then slot in without touching the others. A small
   refactor of `mfd/map.vue`; the style object already has a section per layer.
2. **Sim time in the flight state** (1 Hz): `utc` (seconds since midnight UTC, or full date), `localOffset` (hours),
   `paused`. Everything time-based (clock, ETA, timers, logs) then reads one value.
3. **One "targets" shape for other aircraft**: `{ id, lat, lon, alt, track, gs, vs, kind, label }`, the same from AI
   planes, BeamMP players and BeamNG.Earth's live traffic. The map and a traffic page read only this shape, so
   networking later is a new source, not a new display.
4. **One alert list** (above), instead of each part's own message field.
5. **A wider nav database at build time**: `tools/build_airports.py` also keeps frequencies and navaids (data format
   version 2), even before pages use them; the loader skips record types it doesn't know. Done (#37, 2026-12-08).
6. **Ask BeamNG.Earth for map tiles in the API** (`mapTiles` for other mods), rather than using their internal call
   for years. A short GitHub issue to TecnaGamer.

## Suggested order

After #31 (the BeamNG.Earth update): 1 and 2 (layers, sim time), then the data bar and clock, then the base map
(topo / satellite through BeamNG.Earth's tiles) and a terrain-relative overlay, then traffic, then the engine page.
Navaids (#20) and the flight plan (milestone 4) fit in between as the roadmap already says.

## Decided (dark, 2026-12-04)

- Clock: sim time by default; real time as a setting, shown with a tiny "(IRL)" tag.
- Base map: use BeamNG.Earth's internal tile call for now (named and checked in code, with a comment that it's
  internal), and ask TecnaGamer for an API call.
- Order: milestone 4 (flight plans) next; these items after.
- Most of this list is IFR-minded; VFR features (airspace, VFR reporting points, pattern and frequency info, a chart
  look) come as we go.
- Match real units' behaviour: check how avionics generally do a thing before inventing our own way.

## Open questions

- Terrain colouring: how many ground-height samples per second can we afford (to measure)?
- Traffic: does BeamNG.Earth's live air traffic expose its aircraft to other mods (#31)?
