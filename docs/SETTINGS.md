# Settings

Everything a user should be able to change. Each value lives as a default in one place in the code (named below).
The MFD's SYS page (SETUP, DEBUG) offers some of them, listed in `USER_SETTINGS` (`ui/modules/apps/BeamNGFlight/shared/common.js`):
the user's changes are stored in `/settings/beamngFlight/settings.json` and applied over the defaults. Add to this list
whenever a new value looks like a preference rather than a fact.

## On the SYS page

| setting | default | where |
|---|---|---|
| Display theme (SETUP) | Auto | `SETTINGS.theme` |
| Repeat flight plan (DEBUG) | off | `SETTINGS.repeatPlan`, read by Lua (`nav.setRepeat`) |
| Cabin sound filter (DEBUG) | the plane's own (or 0.0 to 1.0, steps of 0.1) | `SETTINGS.cabinFilter`, read by Lua (`cabin.lua`) |
| Radio on / off (DEBUG) | on | `SETTINGS.radioOff`, read by Lua (`radio.setOff`) |
| Infinite fuel (DEBUG) | off | `SETTINGS.infiniteFuel`, read by Lua (`fuel.lua`); top-up every 1 s (`TOP_UP_S`) |
| Time format (SETUP) | Local 24 h (UTC, local 24 h, local 12 h) | `SETTINGS.timeFormat` |
| Clock: game time / real time (SETUP) | game time | `SETTINGS.clockReal` (real time is tagged IRL) |
| MFD data bar fields 1-4 (SETUP) | GS, DTK, TRK, ETE | `SETTINGS.dataField1` .. `dataField4` (choices: `DATA_FIELDS`) |
| Radar altimeter zero, per plane model (SETUP, ZERO RA / CLEAR) | not set | `raZero_<model>` in settings.json, read by Lua (`core.lua` raZero) |

## Getting Started (#84)

| setting | default | where |
|---|---|---|
| Show the Getting Started panel at each start ("Don't show this again"; settings panel GENERAL) | shown | `gettingStartedOff` in settings.json (`WELCOME_OFF`, `ui/modules/apps/BeamNGFlight/shared/common.js`) |
| Apps ticked for a fresh layout | BeamNG.Earth credits, connection, status bar (altitude not) | `SUGGESTIONS`, `lua/ge/extensions/beamngFlight/layout.lua` |

## The layout (edit mode, #9)

Set by dragging in edit mode (the dock icon's EDIT LAYOUT, the settings panel's INSTRUMENTS tab, Alt+9) and the
dock's tabs or that tab; stored as `layout` in settings.json (one JSON string; before #9 the SYS page's `pfdHeightVh` /
`mfdHeightVh`, carried over once).

| setting | default | where |
|---|---|---|
| Each instrument's place, size, minimized (PFD, autopilot, MFD, the dock icon) | PFD bottom middle, AP left of it, MFD top right, the icon left of the AP | `LAYOUT_DEFAULTS`, `ui/modules/apps/BeamNGFlight/shared/layout.js` |
| Snap distance while dragging (px) | 8 | `SNAP_PX`, same file |
| Gap offered by snapping (screen edges, between instruments; % of screen height) | 1 | `GAP_VH`, same file |
| Smallest width per instrument (% of screen height) | PFD 16, AP 16, MFD 24, icon 2 | `min-vh` on each `Placed`, `ui/modules/apps/BeamNGFlight/app.vue` |

## In place (a default in one spot, ready to be overridden)

| setting | default | where |
|---|---|---|
| Theme | Auto (Day / Night by the game's lighting) | `SETTINGS.theme` (`"auto"`, `"day"`, `"night"`), `ui/modules/apps/BeamNGFlight/shared/common.js` |
| Map range steps (nm) | 1, 2, 5, 10, 20, 50, 100, 200 | `SETTINGS.mapRangesNm`, same file |
| Map range at start (nm) | 20 | `SETTINGS.mapRangeNm`, same file |
| Map orientation at start | track up (the TRK UP / NORTH UP softkey switches) | `SETTINGS.mapTrackUp`, same file |
| Map: click distance that picks a waypoint / airport (px) | 12 | `SETTINGS.mapPickPx`, same file |
| HELP: page width from which the chapter menu sits beside the text and stays open (em) | 44 | `SETTINGS.helpMenuDockEm`, same file |
| Map: picked label flash (ms each way) | 750 | `SETTINGS.mapPickFlashMs`, same file |
| Map: base map at start (MAP → TOPO / SAT) | off | `SETTINGS.mapBase` (`"off"`, `"map"`, `"sat"`), same file |
| Map: terrain shading at start (MAP → TERRAIN) | off | `SETTINGS.mapTerrain`, same file |
| Map: track vector look-ahead at start / its steps (s) | 60 / off, 30, 60, 120, 300, 600, 1200 | `SETTINGS.mapTrackVectorS`, `SETTINGS.mapTrackVectorSteps`, same file |
| Autopilot step sizes per bug (step button and pill wheel; scroll on the button to pick) | SPD 1 / 10, HDG 1 / 10, ALT 100 / 1000, VS 100 / 500 | `SETTINGS.buttonSteps`, same file |
| Panel message time (ms) | 4000 | `SETTINGS.messageMs`, same file |
| Radar altitude shown below (ft above ground) | 2500 | `SETTINGS.raMaxFt`, same file |
| Nearest airports: how many, how often (s) | 10, 1 | `NEAREST_N`, `NEAREST_EVERY_S`, `lua/ge/extensions/beamngFlight/direct.lua` |
| Frame scheduler: time per frame for background jobs / most a job may take to make its deadline (ms) | 4 / 8 | `SOFT_MS`, `HARD_MS`, `lua/ge/extensions/beamngFlight/scheduler.lua` |
| Frame scheduler: paced jobs aim to finish this far ahead of their deadline (x the pace needed) / their least slice a frame (ms) | 2 / 0.25 | `PACE_MARGIN`, `MIN_SLICE_MS`, same file |
| Airport kinds hidden from the nearest list | heliports (the +HELI button shows them) | `HIDDEN_BY_DEFAULT`, same file |

## Not yet a setting (hard-coded; make it one when the panel comes)

- Flight timer: lift-off above 5 m radar altitude, on the ground below 3 m and 30 kt (`LIFTOFF_M`, `GROUND_M`,
  `GROUND_MS` in `lua/ge/extensions/beamngFlight/clock.lua`); real units offer "from power-up" as well (LATER there).
- Terrain shading thresholds (100 / 1000 ft; real units fix them or make the 1000 ft one a setting):
  `RED_FT`, `YELLOW_FT` in `ui/modules/apps/BeamNGFlight/mfd/mapBase.js`.
- Custom map styles (`docs/feature-specs/nav-unit.md`).

- Units: knots / km/h / mph, feet / metres, ft/min / m/s (roadmap: later).
- Autopilot panel size / scale.
- Autopilot key bindings: already settable in the game's Controls (BeamNG.Flight actions); the panel could link
  there.
- Autopilot disconnect on stick input: threshold (profile `limits.override`, 0.3), or off.
- Autopilot climb / descent rate in ALT (profile `limits.maxVs`), maximum bank in HDG (`limits.bank`): per plane
  today; a user cap on top might make sense.
- Radio volume trim (dB, default 0), on top of the game's master × Intercom volume (#61, docs/feature-specs/atis.md).
- UI update rate (`UI_SEND_S` in `lua/ge/extensions/beamngFlight/core.lua`, 30 Hz): lower for slow machines.
| Airport lights: radius round the camera / dropped beyond (m) | 40000 / 44000 | `CFG.radiusM`, `CFG.dropM`, `lua/ge/extensions/beamngFlight/lights.lua` |
| Airport lights: halo size near (m) | 1.6 | `CFG.halo`, same file |
| Airport lights: brightness at night | 0.08 | `CFG.nightBase` / `SUN_BRIGHT`, same file |
| Airport lights: brightness pass (s) | 1 | `CFG.materialsS`, same file |
| Airport lights: sequenced flashers, time between flashers / how long each stays lit (s) | 1/60 / 1/30 | `SFL.stepS`, `SFL.holdS`, same file |
| Airport lights: how a halo shrinks with distance (real size to 12 px, then ^0.25, at least 5 px) | | `tools/halo_dae.py` defaults and `CURVE` in lights.lua (must match) |
| Radio: reception rate, service volumes, antenna height, where the signal starts to fade | 4 Hz; ATIS 60 NM / 25,000 ft AGL, AWOS / ASOS 25 NM / 10,000 ft; 30 ft; 70 % | `RX_EVERY_S`, `VOLUMES`, `ANTENNA_FT`, `FULL_FRAC`, `lua/ge/extensions/beamngFlight/radio.lua` |
| Radio sound: band, compressor, voice and hiss levels by signal; weak-signal effects (flutter, squelch chatter, crackle, squelch tail) | 280-2700 Hz; -23 dB, ratio 6; voice -12 dB and hiss -40 to -20 dB at the edge, -22 dB squelch open; flutter below 0.7 (to -9 dB), chatter below 0.3 (chance squared), crackle 0.2-6 a second, tail -16 dB 150 ms | `AUDIO`, `ui/modules/apps/BeamNGFlight/radio/radio.js` |
| COM radios: frequencies, volume, squelch (no panel yet: #99; dev command `beamngFlight_core.radio`) | active 121.500, standby 118.000, volume 0.8, squelch automatic | kept in `/settings/beamngFlight/radio.json` (like a real radio, through a power cycle); defaults in `newCom`, `lua/ge/extensions/beamngFlight/radio.lua` |
| Radio volume trim (dB, over the game's master x Intercom; not on the page yet) | 0 | `radioTrimDb` in settings.json, read by Lua (`radio.lua` readVolume) |
| Flight server address (`host` or `host:port`; empty = not connected; not on the page yet) | empty | `netServer` in settings.json, read by Lua (`net.lua`) |
| Name other players see (not on the page yet) | `player` | `netName` in settings.json, read by Lua (`net.lua`) |
| Mic automatic gain (levels the voice sent; not on the page yet) | on | `micAutoGain` in settings.json, read by Lua (`net.lua`), applied by the companion (`voice.py`) |
| Mic gain by hand (dB, when automatic gain is off; not on the page yet) | 0 | `micGainDb` in settings.json, as above |
| ATIS pauses: between items, and at the end of the message before it starts again | 0.6 s; 3 s | `GAP_S`, `END_S`, `lua/ge/extensions/beamngFlight/atis.lua` |
