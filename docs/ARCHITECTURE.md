# Architecture

The rule: everything that depends on someone else's code (BeamNG's vehicle API, BeamNG.Earth, a plane mod) sits in
one small module behind a plain interface, so it can be swapped or fixed without touching the rest.

## Distribution

A standalone BeamNG mod that also installs as a BeamNG.Earth add-on (decided 2026-12-04): it works without
BeamNG.Earth (the `world` source), uses only BeamNG.Earth's public API, and its release zip (`tools/release.sh`) has
the layout the Add-ons page needs. Being an add-on is only a way to install and update it (docs/QUIRKS.md). At the
first release: make the repo public, and don't install it through the Add-ons page on a machine with the dev symlink
(two mounted copies).

## Where code runs (decided 2026-12-04)

The aim is a full flight-sim layer over BeamNG and BeamNG.Earth. It is built from the game's own two runtimes, with no
separate program for now:

- **GE / vehicle Lua**: anything that touches the game, the world or the plane (flight state, autopilot, navigation,
  world objects such as runway lights, AI traffic).
- **UI (Chromium)**: display only. The game's UI page blocks Web Workers and has no WebAssembly (docs/QUIRKS.md, #27),
  so UI JS is one thread shared with every app: no place for heavy work. Heavy work in Lua is spread over frames
  (a time budget per frame, as the airport loader does).
- **A separate program**, like BeamNG.Earth's app: only when a feature needs what the game's sandbox doesn't allow:
  files outside the game, the internet (HTTPS from game Lua unchecked), licensed navigation data (procedures, airways),
  hardware (home cockpits, tablets). Or when work is too heavy for Lua even spread over frames: a separate program
  is the only way to another thread. It would plug in as
  another source behind the same interfaces, over a local socket like `dev/remote.py`'s. Ask BeamNG.Earth's API first
  where its app already has the data.

## Flight state: the one contract

Every frame the core builds one table, the **flight state**: named fields in SI units (m, m/s, degrees for angles,
g for load factor), plus, for each field, which source gave it. Everything else (the display now, the autopilot and
navigation later) reads only this table. Field names and units are listed in `lua/ge/extensions/beamngFlight/fields.lua`
and are the API between parts: add fields freely, change one only with every reader.

## Sources

A source is a module in `lua/ge/extensions/beamngFlight/sources/` that provides some fields:

```lua
return {
  id = 'earth',
  name = 'BeamNG.Earth',
  read = function(ctx, dt) ... end,     -- the fields it has this frame (may be partial),
                                        -- or nil, reason when it can't give any now ("not loaded", "map open")
  -- optional: onVehicle(ctx) (the player's vehicle or its plane-ness changed), receive(...) (data sent to it
  -- through beamngFlight_core.sourceData(id, ...), e.g. from the vehicle VM), stop(ctx) (GE extension unloading)
}
```

`ctx` holds `veh` (the player's vehicle object or nil), `vehId`, `plane` (true / false / nil while not known yet)
and `log(msg)`.

The core loads every file in `sources/`, runs each call in `pcall`, and keeps a status per source (`ok`, `inactive`
with a reason, `error` with the message) that the UI shows and the log records on change.

Which source wins a field is one routing table in `core.lua` (`ROUTES`): an ordered list of source ids per field. The
first source that is `ok` and gave the field this frame wins. To use a better way of getting a value, add a source
and put it first in that field's list; to drop a broken one, take it out. Nothing else changes.

Today's sources:

| id | where | gives |
|---|---|---|
| `probe` | `beamngFlight_probe`, a vehicle extension in the player's plane, sending to GE ~30 Hz | airspeeds, attitude, AoA, slip, g, vertical speed, heading in the world frame |
| `earth` | `beamngEarth_api` (BeamNG.Earth's modding API) | lat / lon, altitude, true heading |
| `world` | the vehicle object in GE | altitude and heading in raw world terms: the fallback off BeamNG.Earth |

## Vehicle side

Physics values that only the vehicle VM has (air-relative velocity, air density) come from
`lua/vehicle/extensions/beamngFlight/probe.lua`. The core loads it into the player's vehicle when that vehicle has the
stock `airplaneSurfaces` controller (our definition of a plane) and unloads it when the player leaves. It knows
nothing about GE; it sends a flat table of numbers to `beamngFlight_core.sourceData('probe', ...)`.

## Consumers

- UI: one app, "BeamNG.Flight" (`ui/modules/apps/BeamNGFlight/`, Vue 3: `app.vue` with one folder per
  instrument: `pfd/`, `autopilot/`, `mfd/` (`mfd.vue` and a file per page); shared settings and helpers in
  `shared/common.js`), covers the screen and holds every instrument (PFD,
  autopilot panel, MFD), each placed by its `LAYOUT` entry; transparent and click-through except on the instruments. Split
  instruments into their own apps only when there's a reason. GE sends the flight state, source statuses and the
  autopilot's state as the `BeamNGFlightState` event, only while the app has said hello in the last few seconds.
  Units are converted in the UI.
- UI performance: keep fast-changing instruments on a canvas (one element redrawn, no DOM churn), panels in a
  framework that updates only what changed (Vue 3), and messages small: changing numbers at a fixed rate,
  big data (plans, airport lists) only when it changes. No heavy maths in the UI: no Workers, no WebAssembly there
  (see "Where code runs").
- Later: autopilot, navigation. Each reads the flight state and writes through its own output module (e.g. plane
  controls via a plane profile), never straight into another part.

## Flight management, autopilot, auto-throttle (2026-12-06)

Split as on real aircraft (docs/references/fms.md): the planning side computes paths and targets; the autopilot and
auto-throttle only fly them.

- **Navigator** (`beamngFlight/nav.lua`): our flight management system, lateral half. It holds the flight plan, the
  active leg, sequencing, DTK / XTK and the CDI scale, and publishes them as `state.nav`. A vertical half (altitude
  constraints at waypoints, a descent path, top of descent) and speed targets come here too when they're built, never
  into the autopilot.
- **Autopilot** (`beamngFlight/autopilot.lua` + the vehicle's `ap.lua`): modes and loops. NAV is our LNAV: it reads
  only the active leg. A VNAV mode would read only the navigator's vertical path and arm / capture it like NAV and
  ALTS (the `latArmed` / `vertArmed` slots).
- **Auto-throttle** (SPD): holds a speed. Today the pilot sets it (the SPD bug); speeds from the navigator would be a
  second source, the "selected / managed" split airliners have.
- The data the navigator plans with (airports, later navaids and procedures, #20 #39) stays in its own modules.
  The UI for entering it is per aircraft class (#51): a GA navigator's flight plan page (our MFD FPL) or an airliner's
  CDU.
