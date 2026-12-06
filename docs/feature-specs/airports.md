# Milestone 3: airports

OurAirports' airports and runways in the game; the nearest airports; direct-to with bearing, distance and ETA;
airport lights in the world. Issues #13 (data), #14 (nearest and direct-to), #15 / #58-#60 (airport lights).

Status: data approach agreed with dark (2026-12-04): keep heliports, data generated and gitignored.

## Getting the data in (#13)

What we found:

- OurAirports (public domain) has `airports.csv` (86k rows, 12.8 MB) and `runways.csv` (50k rows, 4.1 MB).
  BeamNG.Earth's launcher downloads both into its cache, outside the game's file system.
- Game Lua can't reach that cache: GE `io.open` goes through the game's virtual file system (an absolute path
  outside it is "No such file or directory"), `os.getenv` gives nothing (docs/QUIRKS.md).
- BeamNG.Earth's API has no airports. Its `places` (Overture POIs) might name an airport but has no runways, and only
  answers for map cells its app has around the player.
- Without closed airports and balloon ports: 72,680 airports (23,321 of them heliports) and 44,718 open runways. Only
  17,542 runways have both ends' coordinates; the rest have ident, length, width and surface only.
- A compact tab-separated file of all of that is 6.7 MB (2.6 MB zipped). GE Lua reads it in 7 ms; parsing every line
  into a table per airport took 400 ms in one go: a visible hitch.

Proposal:

- **A build tool, `tools/build_airports.py`**, downloads the two CSVs from OurAirports (or reads a folder given with
  `--from`, e.g. BeamNG.Earth's cache) and writes one compact file into the mod:
  `lua/ge/extensions/beamngFlight/data/airports.tsv`. Kept: ident, type, name, lat / lon, elevation (ft MSL), IATA
  code; runways: idents, length, width, surface, both ends' lat / lon / elevation / true heading / displaced
  threshold. Dropped: closed airports, balloon ports, closed runways. Heliports stay (dark: keep everything, filter in
  the UI); so do seaplane bases (the CL-215). 72,681 airports, 44,718 runways, 8.9 MB.
- **Not in git.** The file is generated (gitignored); `tools/release.sh` runs the tool so each release ships fresh
  data, and a dev runs it once after cloning. Committing it would add megabytes to the history at every refresh.
- **Loaded in the background.** `beamngFlight/airports.lua`, run by the core, parses the file a slice per frame (4 ms each,
  0.8 s in all) into flat arrays plus a 1° lat / lon grid for nearest-airport lookups and an ident
  index (ident, ICAO, IATA, GPS code). Status `loading` → `ok`, or `error` with the reason (file missing: "run
  tools/build_airports.py").
- Off BeamNG.Earth there's no lat / lon: the airport features report `inactive` ("no position: needs BeamNG.Earth").

Alternatives not taken: reading BeamNG.Earth's cache at runtime (impossible, see above, and its internals); Overture
places (no runways, patchy); downloading from the game (HTTPS from game Lua unchecked, #28; the data would still
need a build step); parsing in the UI (no Workers there, one thread with every app, and fetching a mod file is slow:
docs/QUIRKS.md); tiles loaded on demand (more files
and code for a load that fits in a second of background frames; revisit if memory or time says so).

## Nearest airports and direct-to (#14)

- An airports panel in the BeamNG.Flight app: the ~10 nearest airports (heliports hidden by default) (ident, name, distance, bearing, longest
  runway), refreshed about once a second, sent to the UI only when the list changes (docs/ARCHITECTURE.md). A search
  box takes an ident.
- Direct-to: pick one; the flight state gets `dtoBearing` (initial great-circle true course, deg), `dtoDist` (m),
  `dtoEta` (s, from ground speed), shown on the PFD. One button sets the heading bug to the bearing; following the
  great circle on its own is the NAV mode of milestone 4.

## Airport lights (#15, #58, #59, #60)

Agreed with dark 2026-12-06. Rules and numbers: `docs/references/airport-lighting.md` (FAA AIM 2-1, AC 150/5340-30J,
JO 7110.65 3-4). BeamNG.Earth draws the runways (surface, markings) but no lights; KBJC 30R's drawn threshold matched
OurAirports' runway end to ~3 m across, so lights are placed from our data. Ours for the foreseeable future (dark).

- **Drawing** (tested at KBJC / KDEN 2026-12-06, details and numbers in docs/QUIRKS.md; test tool
  `dev/beamng_flight_dev/.../beamngFlightDev/lighttest.lua`): each light a **halo billboard** (a `.dae` quad with a
  `BB::` node, so it faces the camera and stays round from any side; the game's corona texture, corona-style
  translucent `AddAlpha` material, double-sided). The halo's bright centre is the light: no separate core quad
  (dark). Steady lights as **Forest items** (100000 held ~60 fps; cheap to add). Directional lights (threshold
  green out / red in, approach lights) can't be per-item hidden in a Forest: per runway end a green and a red set,
  only the side facing the camera shown (one dot product per end per frame); as separate TSStatics or small
  Forests of their own (to decide). Brightness by day / dusk / night (materials set when it changes); ~150 nits
  kept colour at night where 1500+ clipped to white. Far away, maybe thinned `drawDot` dots for visibility (not
  needed for cost). The beacon: a real light with a flare, later.
- **Never delete in bulk:** deleting thousands of shape objects, or any Forest (even empty), crashed the game three
  times (crash-reports/). Remove items in batches (300 a frame) and keep Forests for reuse (BeamNG.Earth pools
  them). Positions via `beamngEarth_api.toGame` / `groundHeight`; after a rebase objects are moved, not rebuilt.
- **What each runway end has:** rules, since OurAirports has only `lighted`, length, width and the airport's kind.
  Edge + threshold / end lights on lighted runways (HIRL-style on large airports' long runways, MIRL otherwise);
  PAPI on every lighted end (4 boxes at medium / large airports or >= 6000 ft, else 2); approach lights at large
  airports' long runways, REIL elsewhere. The rules stay as the fallback where no data exists; real per-end data
  from FAA NASR later (#39).
- **When on:** following JO 7110.65 3-4: runway, approach and REIL lights from sunset to sunrise (the game's light
  state); PAPI always; beacon at night; sequenced flashers only when the visibility is under 3 mi
  (`beamngEarth_api.weather().visibilityM`). Deliberate differences for now: with no ATC there's no runway "in use",
  so every lighted runway is lit at night; daytime low-visibility switching comes later. Realism grows with features
  (radios #48, ATIS #61).
- Only airports within ~40 km of the camera.

Issues: #15 runway edge and threshold / end lights (and the shared light layer), #58 PAPI, #59 approach lights /
REIL / sequenced flashers, #60 beacon. Then #61 ATIS as the first radio function (dark).
