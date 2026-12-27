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

`ctx` holds `veh` (the player's vehicle object or nil), `vehId`, `plane` (a plane whose controls
we know, i.e. `airplaneSurfaces` or a profile: true / false / nil while not known yet; only the autopilot needs it)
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
`lua/vehicle/extensions/beamngFlight/probe.lua`. The core loads it into the player's vehicle, whatever it is (#169), and
unloads it when the player leaves. It knows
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

## Frame time: every-frame parts and background jobs (#106, #111)

All our Lua runs on the game's main thread, so every millisecond we take is a millisecond of the frame. Two kinds of
work, both timed on the dev page's frame chart (`frametime.lua`):

- **Every-frame parts** (`core.onUpdate`, each through `frametime.part`): what must happen this frame (the flight
  state, the autopilot, radio reception, the lights' sides, PAPI colours and flashers). Keep them cheap; they get no
  budget, they just cost.
- **Jobs** (`scheduler.lua`): anything that can be spread over frames. One shared budget (4 ms soft, 8 ms for a job
  about to miss its deadline), earliest deadline first, paced so a job due later takes small slices.

Splitting work into a job, what we learned moving the radio stations, the airport loader and the lights (#111):

1. **Write it as a plain loop in a coroutine** (`co = function() ... end`) and yield every so often. Aim for
   0.1-0.5 ms between yields. Measure an item's cost first: calls into the engine cost far more than Lua (QUIRKS:
   a TSStatic ~0.4 ms, a material reload ~0.15 ms, a Forest item ~5 us). When items differ, count cost instead of
   items (`lights.lua`'s `OBJ_YIELD` / `STATIC_COST`). A nested loop needs yields inside too: one big runway's layout
   was 5 ms between per-runway yields.
2. **Report progress**: `coroutine.yield(share done, 0-1)` lets the scheduler pace it to its deadline. A repeated job
   with no natural progress (a search) sets `pace = true` and is paced by how long the last ones took. Without either
   it takes the whole budget, which shows as a spike even when it's under it (the nearest search did, 2-6 ms).
3. **Deadline = when the result is really needed.** It orders the jobs, and pacing aims to finish about half way to
   it, so a tight deadline means big slices and a loose one slow results (the airport load: 5 s, done in ~3 s).
4. **Don't let anyone see half-done work**: build into locals and swap them in when done (radio stations), or keep a
   flag readers check (`a.built`, `airports.ready()`).
5. **Waiting for something outside** (ground heights, a reply): `coroutine.yield('wait')`, skipped for the rest of the
   frame. Never spin, and cap the waiting loop (`MAX_WAIT_FRAMES`: AGENTS.md's bounded loops).
6. **The world changes between yields**: a rebase, the level ending, our code reloading. Cancel the job where that
   happens (`scheduler.cancel(id)`: lights in `dropAirport`, `levelEnded`), and check before touching the world after
   a yield (`lights.lua`'s `pauseJob` / `worldReady`).
7. **`onDone` runs in the frame that finishes the job**: keep it a hand-over. Heavier result handling goes in the job
   (the nearest list reads its airports' records inside the job).
8. **One id per piece of work**: adding a job with a waiting job's id replaces it (a newer brightness pass, a newer
   search); `hurry` brings a deadline closer.
9. **Avoid bursts after the job**: what the job makes should be right when made (lights are made showing the side
   facing the camera; switching hundreds at the end was 11 ms in one frame), and every-frame code should touch only
   what changed.

What slicing can't fix: a pause of ~15-20 ms now and then that lands in whichever part is running, most often while
loading (our heap growing; likely Lua's garbage collector or string table, which work over all of GE Lua's memory).
Making fewer strings and tables in hot loops makes them rarer: big tables sized up front (`table.new`, the airport
loader: fewer slow slices), strings made once (`lights.lua`'s ground keys).

To measure a job: the dev page's chart ('job: <name>'), or sample `http://127.0.0.1:51918/state.json` (each part's
avgMs / maxMs over the last window) while making the work happen, e.g. after reloading our code (TESTING.md).
