# Testing recipes

Ways to check a change yourself, through the dev-only mod's remote (`dev/remote.py`, AGENTS.md "Testing and
releases"), before asking dark to look. Script what a script can check; dark judges looks and feel.

## Health and state

- `python3 tools/smoke.py check` (or `log`): one-command health check of the running mod: version, the sources'
  states, plane detected, our `E` / `W` lines in the log. Add `--model <vehicle>` to check the plane.
- `http://127.0.0.1:51918/state.json` (`beamngFlightDev_web`): the live flight state, i.e. what the UI gets.
- `python3 dev/remote.py lua '<GE Lua>'`: query anything; `return dumps(x)` for tables. A module's locals:
  `debug.getupvalue(fn, i)`. In Python helpers, `remote.send(kind, arg)` from `dev/remote.py`.
- Give the log a few seconds after an action before grepping it.

## Faking and driving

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

## Camera and screenshots

- Save `core_camera.getActiveCamName(0)`, hide the UI with `ui_visibility.set(false)` for shots, then restore with
  `commands.setGameCamera()` + `core_camera.setByName`; dev helpers `beamngFlightDev_remote.cam` / `camAt` / `shot`.
  Ask dark before moving their camera (memory: visual checks).
- `remote.final()` falls back to the vehicle's height when BeamNG.Earth has no ground yet (1.5 km too high after a
  jump); `remote.papi()` doesn't.

Automating whole test runs (the smoke test first) is #92.
