# Nav unit (MFD) and the flight deck

A multi-function display with a moving map and pages (nearest, direct-to, airport info; the flight plan in
milestone 4, approaches in 5), next to the PFD and the autopilot controller. Between milestones 3 and 4; the UI moves
to Vue 3 first (#6).

Status: agreed with dark (2026-12-04).

## The flight deck: three displays, one design language

Agreed with dark (2026-12-04): separate displays, the way integrated cockpits do it, styled alike.

- **PFD**: attitude, tapes, autopilot mode annunciations, the direct-to bearing. Always visible, never pages. (Exists;
  canvas.)
- **MFD**: the nav unit below. Pages, map, softkeys.
- **AP controller**: mode buttons and bug knobs, always one click away. (Exists as the AP panel.)

Each is its own component inside the one full-screen BeamNG.Flight app, placed by the player's layout
(`shared/layout.js`, `shared/placed.vue`; moved and resized in edit mode, #9).

Generic, standard avionics words only (PFD, MFD, NRST, FPL, direct-to, CDI, OBS, waypoint, active leg, softkey, range,
track-up). No product names, no branded feature names, and no page-for-page copy of any one maker's unit.

## Vue 3 first (#6)

The current app is AngularJS with its HTML built in JS strings; a paged unit with a map and softkeys outgrows that.
The game supports Vue UI apps (`app.vue`; `lua/ge/extensions/ui/uiMods.lua` lists `vueFile` / `hasAppVue`) and its own
Vue components (`@/common/components/...`). Port the existing app (PFD canvas, AP panel, airports panel) to Vue with
no change in behaviour, test, then build the MFD in it. Research before the port: how a Vue app is declared and loaded
(read the game's own Vue apps), how it gets GE events, and whether the auto-reload on file change still works.
Research done (2026-12-04): findings in docs/QUIRKS.md.

## Input: mouse first

- Click: softkeys, page tabs, list rows, buttons.
- Scroll wheel as the knob: over the map, range in / out; over a list, move the selection; over a value (a bug, the
  OBS course), change it with the same speed-up ladder as the AP pills.
- Key bindings (game Controls, like the AP's) for a few: range in / out, direct-to, next page, later more as needed.

## MFD pages

| page | what | when |
|---|---|---|
| MAP | moving map (below), range, north-up / track-up | now |
| NRST | the nearest airports (today's airports panel), later navaids | now |
| Direct-to | pick by code or from a list, shows bearing / distance / ETA | now (moves in from the panel) |
| INFO | one airport: elevation, runways (idents, length, width, surface, lighted), position | now |
| FPL | the flight plan | milestone 4 |
| PROC | approaches | milestone 5 |
| SYS | system pages: SETUP (settings), STATUS (versions), DEBUG (ours) | built 2026-12-06 |

Softkeys along the bottom edge, labelled per page. A page bar along the top, or a softkey group, to change page.

Built (#29, 2026-12-04): a page bar (wheel over it: next / previous page), five softkeys. NRST: click selects, double-click
goes direct, the wheel moves the selection; softkeys DTO, INFO (the selection), HELI. DTO: the active target and a code
box; ENTER, HDG, INFO, CLEAR. INFO: the target's or the selection's details and runways (bearing and distance worked
out in the UI, so they stay live); DTO, NRST. Lua answers `airport('info', code)` with its own event,
`BeamNGFlightAirportInfo`. The airports panel is gone. Theme: `state.light` from `core_environment.getLightState()`.

SYS (2026-12-06), after real units' auxiliary system pages: softkeys SETUP / STATUS / DEBUG pick the view. SETUP is a
list of settings with a cursor (wheel or click); ◀ ▶ step the value as a setup page's knob would, a click on the value
steps it too, DEFAULT puts it back. Only changed values are stored (Lua, `/settings/beamngFlight/settings.json`,
`settings.lua`), and the UI applies them over its `SETTINGS` defaults (`USER_SETTINGS` in `shared/common.js` lists what's
offered). STATUS shows the versions, as a real unit's system status page shows software and database versions:
BeamNG.Flight (stamped into the release zip by `tools/release.sh`; a development copy shows that), the panel build, BeamNG.drive,
BeamNG.Earth's app version and API version (`api.earthVersion()`, `api.version()`) and the vehicle. DEBUG holds
switches for testing that no real unit has, on its own view so they don't pass for real features; first: repeat the
flight plan. Deliberately not on HELP: HELP stays the manual.

## The map

Drawn on a canvas, 2D: the game's UI has no WebGL, no Workers, no WebAssembly (docs/QUIRKS.md). Canvas 2D is quick
enough for a vector map (2,000 lines in 17 ms; a map at 20 nm shows tens to a few hundred airports).

- Drawn in software: the game runs the UI's browser with GL disabled (docs/QUIRKS.md), so no acceleration. Keep it
  cheap: the static layers (background, rings, runways, airports, labels) on an offscreen canvas redrawn only when the
  view moves past a margin, the range or style changes; each frame only copies it into place, rotated / shifted, and
  draws the plane and the route on top. Redraw at a modest rate (e.g. 10-20 Hz), not on every state message.
- Layers, bottom up: background; range rings; runways (lines from both ends' coordinates where known, else a symbol);
  airports (a symbol by kind, ident label when the range allows); the direct-to / route line; the plane; overlays
  (range, orientation, wind later).
- Projection: azimuthal equidistant around the plane (true distances and bearings from the plane; fine to a few
  hundred nm).
- Range steps: 1, 2, 5, 10, 20, 50, 100, 200 nm. Declutter by range: labels and small airports go first.
- Data: the plane's position and track come with the flight state (30 Hz). Airports in view come from GE as their own
  event, sent only when the view moves past a margin or the range changes (big data only when it changes,
  docs/ARCHITECTURE.md): compact arrays, runways only where both ends are known.
- Built (#30, 2026-12-04): as above, but no offscreen canvas: drawing everything each frame at 12 Hz took 0.5 ms
  (20 nm, 33 airports) to 1.6 ms (200 nm, 400 airports) at 562 x 361 in game, so the cache isn't worth its code yet.
  Plane in the middle, range to the nearer edge, rings at half and full range. GE answers `beamngFlight_core.map(lat,
  lon, radius)` with `BeamNGFlightMap` (beamngFlight/map.lua): up to 400 airports, biggest kinds first, then nearest
  (`more` when cut), and runways with both ends known as flat lat / lon arrays; 3 ms at 40 nm, 30 ms at 300 nm. The map
  asks for 1.8 ranges around the plane and again after 0.3 ranges of travel. Declutter by range: small airports' and
  seaplane bases' symbols to 100 nm, heliports' to 20; idents L 200, M 100, S / W 20, H 5. `track` comes from
  BeamNG.Earth's pose (ve, vn) or the world velocity, absent below ~5 kt. Wheel over the map: range; softkeys RNG −,
  RNG +, TRK UP / NORTH UP, HELI.
- Base map and terrain (#32): the MAP softkey opens the layer keys TOPO / SAT (BeamNG.Earth's map tiles, through
  its internal `beamngEarth_settings.mapTiles` until its API has a call: `beamngFlight/tiles.lua`), TERRAIN (relative
  terrain shading from `api.groundHeight` samples: `beamngFlight/terrain.lua`) and TRK (track vector look-ahead).
  The map is an ordered list of named layers (`mfd/map.vue` LAYERS); the base map and terrain are one north-up
  picture redrawn only when stale (`mfd/mapBase.js`) and turned each frame. References: `docs/references/map.md`.

## Styling: themes and style sheets

Light and dark, and room for custom styles later, from one model:

- **Chrome** (frames, softkeys, text, lists) uses CSS custom properties (`--bnf-bg`, `--bnf-text`, `--bnf-accent`,
  ...). A theme is a set of values for them.
- **The map** uses a style object (JSON): background, range rings, runway fill and outline, airport symbol colours by
  kind, label font and halo, route and direct-to colours, line widths. The renderer reads only this object, never
  hard-coded colours.
- **Built in**: *Day*, a light, paper-chart look (cream ground, magenta and blue airport symbols, thin dark text with
  halos: inspired by classic VFR charts, not a copy of any chart's legend), and *Night*, dark and dim for flying at
  night. The PFD and AP controller follow the theme's chrome colours.
- **Custom styles** (later, with the settings panel #8): extra style files in the user folder, picked in settings.
  The format comes first; loading user files waits until there's a settings panel to pick them in.

## Decided (dark, 2026-12-04)

- **Placement**: PFD (bottom middle) and AP controller (left of it) stay about where they are; the MFD goes top
  right.
- **Map orientation**: both, as real units offer: *North up* and *Track up* (the map turns so the ground track points
  up: the standard for a moving map, since wind makes heading and track differ). Default track up. Needs a `track`
  field in the flight state (direction of the ground velocity, deg true); below a few knots of ground speed, track up
  falls back to heading.
- **Theme**: *Auto* by default, Day by day and Night by night from the game's time of day (BeamNG.Earth sets it to the
  real sun; read the game's own time of day, e.g. `core_environment.getTimeOfDay()`, checked before use). The settings
  panel (#8) offers Auto / Day / Night; until then one default (`SETTINGS`, docs/SETTINGS.md).
