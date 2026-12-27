# Testing recipes

Ways to check a change yourself, through the dev-only mod's remote (`dev/remote.py`, AGENTS.md "Testing and
releases"), before asking dark to look. Script what a script can check; dark judges looks and feel.

## The dev tools

The dev-only mod `dev/beamng_flight_dev/` (linked as `<user folder>/mods/unpacked/beamng_flight_dev`, never
released) and the scripts in `dev/`:

- Mod Dev Tools app: reloads single extensions; test switches (infinite fuel, autopilot trace, cabin filter,
  BeamNG.Earth CPUs via `dev/cpucap.py`, which `dev/earth.sh` starts with BeamNG.Earth).
- Flight recorder `beamngFlightDev_recorder` (charts at `/flight`, summaries `dev/flightlog.py`): Flight tests below.
- Test pilot `beamngFlightDev_testpilot`: flies scripted plans (`dev/testplans/`) through our autopilot without dark.
- Rebase logger `beamngFlightDev_rebaselog`: every frame around each BeamNG.Earth rebase (positions, the velocities
  from each side, f.vs and its source, track) to beamng.log; load it with `extensions.load`. Its top comment has the
  columns.
- Debug page `http://127.0.0.1:51918/` (`/state.json` for scripts).
- `dev/remote.py` (UDP, 127.0.0.1): reloads our code and queries the game (`lua '<GE Lua>'`, `vlua '<vehicle Lua>'`
  for the player's vehicle).

## Health and state

- `python3 tools/smoke.py check` (or `log`): one-command health check of the running mod: version, the sources'
  states, plane detected, our `E` / `W` lines in the log. Add `--model <vehicle>` to check the plane.
- `http://127.0.0.1:51918/state.json` (`beamngFlightDev_web`): the live flight state, i.e. what the UI gets.
- `python3 dev/remote.py lua '<GE Lua>'`: query anything; `return dumps(x)` for tables. A module's locals:
  `debug.getupvalue(fn, i)`. `python3 dev/remote.py vlua '<vehicle Lua>'` does the same in the player's vehicle
  (`obj:getRelativeAirDensity()`, `electrics.values.rpm`, a controller's state); tables come back as JSON. In Python helpers, `remote.send(kind, arg)` from `dev/remote.py`.
- Give the log a few seconds after an action before grepping it.

## UI tests (#170)

`python3 dev/uitest.py` clicks through our UI in the running game and prints PASS / FAIL per test (`--list` says what
each checks; names run only those). Tests are small Python files in `dev/uitests/`: `ui.click('.bnf-dock .icon')`,
`ui.see('.bnf-window .head b', 'GETTING STARTED')`, `ui.check(...)`; the steps are in `dev/uitest.py`, class `UI`.

- A click fails when a mouse couldn't make it: the element is off the screen, or covered (another UI app over it is
  named). That is how a player loses a button we can still find by script.
- It doesn't test the game's own mouse handling, nor looks: dark judges those.
- A new page or panel gets a test here. Tests put back what they change, but they do click around on screen: tell dark
  first when it's their game.
- One-off questions to the page: `python3 dev/remote.py js 'return document.querySelectorAll(".bnf-box").length'`.

## Guided review (#175)

`python3 dev/review/review.py <tour>` steps dark through a batch of changes in the running game: it brings the UI to each
change by itself, rings it, and a card says what it was, what it is and what to look at, with buttons for the answer
(kept in `feedback.local/`). States that are hard to get for real (another player on the server) are made up in the page.
Tours are data, in `dev/review/tours/`; the format, and how to use it in another project: `dev/review/README.md`.

- A change players see gets a step in the batch's tour, in the same commit, with the clicks and values it was tested with.
- Check the tour with `--auto` before giving it to dark. The game must run the build with the changes in it.

## Flight tests (#120)

- The flight recorder (`beamngFlightDev_recorder`) writes a CSV per recording, in game time, to `<user folder>/beamng_flight_dev/flights/`:
  our flight fields (SI), autopilot modes and bugs, throttle, rpm, brakes, fuel, air density and temperature, mass, and extra
  electrics per plane (its `EXTRAS` table, or `start({ extras = {...} })`). Start / stop: Mod Dev Tools ("Flight
  recorder"), the page below, or `python3 dev/remote.py lua 'return beamngFlightDev_recorder.start({ rate = 10, label = "climb" })'`
  / `...stop()`.
- `http://127.0.0.1:51918/flight`: record / stop with a label and rate, and a recording as charts (live while it
  records; hover for values, drag to zoom, double-click for all).
- `python3 dev/flightlog.py [file]` (newest by default; `--list`): takeoff roll, climb rate per 1,000 ft band, level
  stretches with the speed and how fast it's still changing, and per test-pilot stage the step response against the
  bug (overshoot, settling time, swing period). Read it after a test flight instead of the raw CSV.
- `python3 dev/flightzip.py [--days N] [--dry-run]` (#140): gzips recordings older than 7 days (about a third of the
  size); `dev/earth.sh` runs it when BeamNG.Earth starts. flightlog.py reads the `.csv.gz`; the /flight charts list
  only unzipped recordings.
- The game's air (#126): `python3 dev/airsweep.py [FROM TO STEP]` holds the player's vehicle (gravity 0), teleports
  it through the heights and prints density, pressure and temperature as CSV, then puts it back; `--check` compares
  a few heights with the model in docs/game-air.md (after a BeamNG update: did the air change?). Not mid-flight. To
  fly at other sea-level temperatures: `core_environment.setTemperatureProfile({ averageC = 0 })`, undo with
  `core_environment.resetTemperatureProfile()` (`be:setSeaLevelTemperatureK` alone is overwritten every frame).

## Test pilot: scripted flights without dark (#123)

The dev mod's `beamngFlightDev_testpilot` flies a test plan through our own autopilot, so an agent can run a flight
test (an autopilot step test, a climb, a steady-speed check) while dark is away. How it works, in detail: the top
comment of `dev/beamng_flight_dev/lua/ge/extensions/beamngFlightDev/testpilot.lua`. The plan format and the plans
there: `dev/testplans/README.md`.

- **Where:** a plain sandbox map (smallgrid), the plane spawned at the origin. Over BeamNG.Earth it works with a
  start at `x` / `y` 0 (the anchor) and the turn-back never triggers (each rebase moves the origin to the plane):
  `strato-rebase-vs.json` climbs through rebases (#117; `beamngEarth_core.setRebaseDistance(2000)` for many).
- **Run:** `python3 dev/remote.py plan start dev/testplans/<plan>.json`, then `plan status`, `plan skip` (the stage
  it's in), `plan stop`. Or watch on `http://127.0.0.1:51918/flight`: a bar with the stage, what it waits for and its
  time against its limit, an expandable list of all stages and how each went, Skip and Stop; dashed lines on the
  charts where each stage begins.
- **The start** is a cruise start: the plane is first teleported to the map's spawn point (so a reset afterwards
  lands it there, on the ground, docs/QUIRKS.md), then placed in the air 30 km back from the origin (`behind_km`) at the
  plan's height, heading and speed, and the autopilot holds it (HDG, ALT, SPD). Not flying within 30 s: the vehicle
  is reset (spawn point, no speed, repaired) and the plan stops with the reason.
- **Guards** stop the plan and leave the autopilot holding altitude at the start's speed: too slow (the profile's
  `protectIas`), too fast, bank / pitch past the profile's trip limits, too low, damage, the autopilot disconnecting.
- **Turn-back** at 60 km from the origin (`radius_km`; the physics shakes far out, docs/QUIRKS.md): a turn toward the
  origin that ends on the bearing to it. The stage's clock is paused during the turn. To test the turn-back itself, start near it:
  `dev/testplans/turnback.json` starts 55 km out flying away.
- **Results:** the recorder runs for the whole plan (label = the plan's name), with a `stage` column;
  `python3 dev/flightlog.py` summarizes each stage. The log (`testpilot:` lines) says when each stage ended, gave up
  (`max_s`) or was skipped, and why a plan stopped.
- **Long runs:** a plan takes as long as its stages (game time; the game can't run faster than real time). Wait for
  it in a background loop on `plan status` rather than polling by hand. A reload of the dev mod's test pilot ends a
  running plan; reload `beamngFlightDev_web` freely (the page is read from disk on each request).
- Before a plan: nobody else flying the plane (it moves it); infinite fuel (Mod Dev Tools) for long ones.

## Co-pilot: an agent alongside dark's flight (#143)

When dark asks for a co-pilot: `dev/copilot.py` (usage in its docstring), on session-only cron timers
(CronCreate), each run answered in one spoken sentence. Stop the timers when dark lands or asks.

- `status` every 2 min: altitude, speeds, VS, next fix, autopilot modes and selected altitude, in aviation units (the
  debug page's fields are SI; `ap.alt` is the selected altitude, `ap.altHold` goes stale in VS). Compare with the
  plan and flag anything off. Appends to `<user folder>/beamng_flight_dev/copilot.log`.
- `atis` every 4 min: COM 1 to the nearest ATIS, or the destination's within 60 NM (`--range`).
- `descent --to FIX --at FT [--ias KT]` on request: the VS needed now, and start points per VS with the altitudes at
  each fix. The plan stores no altitude restrictions (#54): ask dark for the chart's. It plans no slowdown: add about
  10 NM level to slow down before the approach (flight 7).
- Keep the flight recorder running for questions afterwards (drag, speeds: `dev/flightlog.py`).

## Faking and driving

- Driving the autopilot from a script: `beamngFlight_core.ap(cmd, arg)`, as the panel does (`altSet` / `spdSet` /
  `vsSet` / `hdgSet` set a bug to a value in ft, kt, ft/min, deg). Its buttons toggle (`alt` with ALT active goes
  back to PIT, `spd` with SPD on turns it off), and switched off it still reports its last modes: engage fresh
  (`toggle`, which starts in ROL / PIT) and decide by the live state, `package.loaded['beamngFlight/autopilot'].ui()`
  (the core's copy is a frame old). `vs` takes the current vertical speed as its bug: set `vsSet` after it. A latched
  SPD OFF caution takes one `spd` press to acknowledge, then one to engage. (The test pilot does all this, #123.)
- A plane state without touching files: `package.preload['beamngFlight/planes/<model>'] = function() return
  require('beamngFlight/planes/default') end`, then reload core; remove it after.
- A UI event's payload, without the UI: wrap `guihooks.trigger`, call the core function, put it back:
  `local got; local t = guihooks.trigger; guihooks.trigger = function(n, d) if n == 'BeamNGFlightPlanes' then got = d
  end return t(n, d) end; beamngFlight_core.planes(); guihooks.trigger = t; return dumps(got)`.
- Reading UI state from the page: `be:executeJS` with `bngApi.engineLua('probe=...')`, then read `probe` through
  the remote (`[=[ ]=]` around the JS when it contains `]]`); or `console.log` from `executeJS` and grep the log.
- The radio (#97): tune with `beamngFlight_core.radio('active', 125.6)` (also `'standby'`, `'swap'`, `'squelch'`,
  `'volume'`); what a receiver would hear anywhere: `package.loaded['beamngFlight/radio'].receiveAt(khz, lat, lon,
  altM)` (label, signal); a forced signal to hear the fade parked: `...forceSignal(0.15)` (`nil` ends it); what the UI plays: `window.__bnfRadioInfo()` through the probe above (context state, the
  clip, each channel's station and voice / hiss / volume gains).
- The plane on a runway, lined up for takeoff: `beamngFlightDev_remote.lineUp('KAPA', '17L', 150)` (m past the
  threshold). Far away it teleports through BeamNG.Earth first and lines up once the world has loaded. Tell dark
  first: it moves their plane.
- A vehicle respawn: `core_vehicle_manager.reloadVehicle(0)` (`obj:requestReset` isn't one).
- Opening a game menu: `extensions.ui_router.navigate(route, params)` (docs/QUIRKS.md); tell dark first, it takes
  over their screen.

## Performance

- Our frame times: `python3 dev/perfcapture.py [seconds]` (default 60): frame rate, frame time percentiles, our parts'
  mean / max (`frametime.lua`), the frames over 50 ms with what ran in them, and engine phase samples. Our code is
  usually ~1 ms of the frame; when frames are slow and ours aren't, look at BeamNG.Earth.
- CPU or GPU bound: `VariableRegistry.get('$fps::cpuTime', -1)` and `'$fps::waitForGPU'` (QUIRKS). 2026-12-10 at
  30,000 ft on BeamNG.Earth: CPU 19-44 ms, GPU wait under 1 ms.
- BeamNG.Earth's own profiler (its internals, read only; QUIRKS 2026-12-10): `local p =
  package.loaded['beamngEarth/profiler']; p.setMode('full'); p.setEnabled(true)`, wait (600 frames kept), read
  `package.loaded['beamngEarth/frameprofile'].analyze()` (`observations`, `series.cpu` / `series.mod` = its own scopes:
  world, far, sea+trees, net, draw...), then put back what it was (`enabled = false`, `mode = 'essential'` by default).
  It opens a window on dark's screen: say so first. Findings so far: #112.

## Camera and screenshots

- Save `core_camera.getActiveCamName(0)`, hide the UI with `ui_visibility.set(false)` for shots, then restore with
  `commands.setGameCamera()` + `core_camera.setByName`; dev helpers `beamngFlightDev_remote.cam` / `camAt` / `shot`.
  Ask dark before moving their camera (memory: visual checks).
- `remote.final()` falls back to the vehicle's height when BeamNG.Earth has no ground yet (1.5 km too high after a
  jump); `remote.papi()` doesn't.

Automating whole test runs (the smoke test first) is #92.

## The companion add-on

- Run it by hand from the source: `python3 companion/run.py`; or packed, as players get it, with BeamNG.Earth's
  Python: `python3 tools/build_companion.py`, then `<BeamNG.Earth app> --run-addon
  companion/build/beamng-flight-companion.py` (Linux: the AppImage). Only one at a time:
  stop it before starting it from the Add-ons page (same port).
- From the Add-ons page, before it's in BeamNG.Earth's list: an entry in BeamNG.Earth's local list,
  `<data>/addons/local.json` (`<data>`: BeamNG.Earth's data folder, `~/.cache/beamng-earth/` on Linux; not its `cacheDir`, docs/QUIRKS.md), with `local: {file, tag}` naming
  the packed file (`companion/build/`) (BeamNG.Earth's docs/ADDONS.md, "The local list"). Install copies the file: build and install
  again after an edit.
- In game: `state.json`'s `companion` (link state, its version) and `metar` (count, box, `ageS`, station ids);
  one report: `python3 dev/remote.py lua 'return package.loaded["beamngFlight/metar"].get("KDEN")'`. Log lines
  tagged `companion:` / `metar:`; the companion's own output in its console or `run.log` beside the installed copy.
- Ports, all on 127.0.0.1: 51930 the companion (shipped); dev only: 51917 remote, 51918 debug page, 51919 cpucap,
  51920 the companion probe.

## Flight server (#151)

- Build and test (Go 1.22+): in `server/`, `go test -race ./...` (a real server on UDP loopback, players as
  sockets: relay, here, bye, drop, refusals, junk); `CGO_ENABLED=0 go build -trimpath -o build/beamng-flight-server .`
  gives one static binary (`GOOS=windows` / `darwin` for others; `-ldflags "-X main.version=..."` stamps a version).
- Run one: `build/beamng-flight-server [-port 51940] [-max 64]` (a LAN machine makes a better test than this one).
  It logs joins and leaves.
- Load test (#158): `go build -o build/loadtest ./cmd/loadtest`, a server with room
  (`build/beamng-flight-server -max 5000`), then `build/loadtest [-server host:port] [-players 100] [-duration 10s]`
  (also `-interval`, `-warmup`, `-drain`, `-pid`). Prints bytes each way (total and per player), relay delay and
  loss, the "here" round trip, and the server's CPU and memory when it runs on the same machine (found by name).
  Watch its own CPU line: near all cores, the load test is the limit. From another machine it measures the network
  too (no server CPU then). Results: `docs/feature-specs/network.md` "Load".
- Point a game at it (needs the companion running, built with the network service: `tools/build_companion.py`, then
  install it again): `package.loaded["beamngFlight/settings"].set("netServer", "<host>")` and `.set("netName",
  "<name>")` through the remote; `package.loaded["beamngFlight/net"].ui()` shows the link and the other players.
- Push to talk: `beamngFlight_core.radio("ptt", true)` / `false`; what COM 1 hears:
  `package.loaded["beamngFlight/radio"].message(99).rx.com1` (`station.label`, `signal`); where it would be heard:
  `...receiveAt(khz, lat, lon, altM)`. With SYS DEBUG Radio OFF nothing is received:
  `package.loaded["beamngFlight/radio"].setOff(false)` turns it on until the next reload.
- Two machines: each one's companion and game, one server; the second game can be moved with
  `beamngEarth_api.teleport(lat, lon, name)`. From the main menu into BeamNG.Earth's world:
  `freeroam_freeroam.startFreeroamByName("beamng_earth")` (the remote's answer is lost while it loads).
- Voice (#155) without a second machine: `python3 dev/talker.py` (options in its docstring) joins a server as a
  headless player 1 NM north of the game's plane on its COM 1 and talks: `--wav file`, `--tone`, `--mic`, or
  `--record` (a bell, then your line, then sent: hear yourself as others will). `--listen S` stays as a listener
  and reports frames, loss and arrival spread (run it on the second machine while the game pushes to talk:
  `beamngFlight_core.radio("ptt", true)` / `false`). What the UI played: `window.__bnfRadioInfo().voice` (frames,
  lost, late, restarts, `delayS` arrival to heard) through `be:executeJS`. The companion logs each talk ("voice:
  sent N frames, gain, microphone latency") in its `run.log`; the game logs a microphone error as `net: voice:`.
- Companion and server without the game: a fake link object (`send(msg)` collecting messages) handed to
  `NetworkService().connected(...)`, and `on_message({"t": "netServer", ...})` / `netState`.

## BeamMP server (#146)

A local BeamMP server, to learn its plugin side and test our multiplayer parts (findings: `docs/feature-specs/beammp-research.md`). Hosts run the official binary in
Docker (game-server panels) or bare, so ours is that binary in a rootless Podman container (`dev/beammp/Containerfile`,
Debian 13): what works here (Lua plugins in `Resources/Server`, mod zips in `Resources/Client`) works on hosts.

- `dev/beammp.sh build | start | console | logs | stop | dir` (usage in its header). Port 30814 TCP + UDP on
  127.0.0.1; data folder (`ServerConfig.toml`, `Resources/`, logs) outside the repo, `dev/beammp.sh dir`.
- It needs an AuthKey even when `Private = true` (it exits without one; players joining are checked against BeamMP's
  backend with it): from keymaster.beammp.com with a BeamMP account, into the data folder's `ServerConfig.toml`.
  It's a secret: never in the repo.
- Another version: `VERSION=v3.9.4 dev/beammp.sh build`.
- On another Linux machine (a real network between server and players): `dev/beammp.sh remote <ssh host> install`
  puts the server there as a systemd service (`dev/beammp/beammp-server.service`: starts at boot, restarts after a
  crash) under the user `beammp`, with the local config (the AuthKey, first time only), the test plugin and test
  mod; `update` resends those and restarts; `start` / `stop` / `restart` / `status` / `logs [lines]`. It needs SSH as
  `beammp` and as root (an SSH alias with the key; the host's details stay in `~/.ssh/config`, not here). Stop the
  local server first: one AuthKey, one server. Players join it by its LAN address.
- A game joining it: `dev/beammp.sh launcher` builds BeamMP's launcher for Linux in a container (BeamMP ships none) into
  `~/.local/opt/beammp-launcher`; `dev/beammp.sh play` starts it and the game on a separate user folder
  (`BeamNG.drive-mp` beside the normal one, mounted over it for the launcher and game only, since the Linux launcher
  ignores `--user-path`; settings copied the first time), since joining turns off every mod the server doesn't send. In game: BeamMP's menu, log in or play as guest, Direct Connect `127.0.0.1` port `30814`.
  Launcher log: `Launcher.log` in its folder; the game's: `BeamNG.drive-mp/current/beamng.log` (written in batches:
  leave the server to flush it). Two players on one machine: `dev/beammp.sh play 2` in a second terminal (its own
  user folder `-mp2`, launcher copy and ports 4454/4455); it joins as a guest, since the server kicks an account
  that's already connected. The Linux launcher joins once per run: after leaving a server, close the game and run
  `play` again.
- BeamNG.Earth on it: `dev/beammp.sh remote <ssh host> earth <zip>` with Earth's release asset
  `BeamNG.Earth-BeamMP-Server-<version>.zip` (the players' app version) puts its client zip and plugin on the server
  and its map in the config (`earth off` undoes it; `Private = true` keeps it off every list). Joining the players'
  way, through Earth's app in the normal user folder: with the game closed, `dev/beammp.sh earthmp on` (saves the mod
  list, turns on Earth's "Start BeamMP with BeamNG.Earth", points it at our launcher), start Earth as usual, Direct
  Connect; afterwards, game closed, `earthmp off` puts the mod list back (joining switches mods off and BeamMP never
  turns them on again).
- Our mod and planes in a session: `dev/beammp.sh remote <ssh host> client add <zip>...` (`rm <name>`, `list`) puts
  client mods on the server, which sends them to each player who joins. Ours as players get it: the zip from
  `tools/release.sh dev --dry-run` (`beamng-flight.zip`). A plane mod must be there too, or the other players don't
  have it (only on a private dev server: plane mods aren't ours to share). A car only exists for the others once
  spawned in the session; with none, the vehicle selector tries to replace the car the camera follows (refused).
- Client test mod `dev/beammp/client/bngfmptest` (packed into `Resources/Client` at each start, sent on joining):
  times event round trips through the launchers and the server (ping, sizes, a 50/s voice-like stream) and lists the
  mods active in the session; results in the game's log, tag `beamngFlightMpTest`.
- Test plugin `dev/beammp/plugins/BeamNGFlightTest/main.lua`, mounted into `Resources/Server` (the server reloads it on
  save): logs joins with the backend's identity, echoes the client event `bngfPing` as `bngfPong`, logs vehicle
  positions every 5 s. Its lines are tagged `[BeamNGFlightTest]` in `dev/beammp.sh logs` and `Server.log`.

## Crash reports

Only when dark asks or you notice a crash. One folder per crash in gitignored `crash-reports/`, named by crash time
`YYYY-MM-DD-HH-MM-SS`: a `summary.md` (versions, what was happening, verdict, findings and how) and other files only
when they add something (log tail, crashing stack, the minidump from `<user folder>/temp/crashReports/`). Linux core
dumps: `coredumpctl list` / `info <pid>`; never copy the core.
