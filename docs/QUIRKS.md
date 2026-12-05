# Quirks and findings

Things about BeamNG.drive, its Lua/UI, plane mods and BeamNG.Earth that aren't obvious. Add to this as you go; date
entries. Entries marked *(darks-tweaks)* were learned there and copied here.

## BeamNG.drive: mods, Lua, UI

- (2026-12-04, darks-tweaks) The mod manager mounts every `*.zip` anywhere under `mods/` as its own mod, including
  inside an unpacked (or symlinked) mod's folder. A release zip left in the dev repo got mounted and its older files
  shadowed the live ones. Build release zips outside the repo; watch the log for unexpected `mountEntry` lines.
- (2026-12-04, darks-tweaks) `extensions.load` of an already-loaded extension does nothing; reloading needs an unload
  first.
- (2026-12-04, darks-tweaks) BeamNG's file system lowercases names it writes: `jsonWriteFile('/settings/fooBar.json')`
  creates `settings/foobar.json`. Reading back with the same mixed-case path works.
- (2026-12-04, darks-tweaks) Vehicle extensions are globals in the vehicle VM, so `rawget(_G, name)` is a cheap way to
  notice one loading or reloading. GE talks to a vehicle with `veh:queueLuaCommand(str)`; the vehicle answers with
  `obj:queueGameEngineLua(str)`.
- (2026-12-04, darks-tweaks) The game's GE Lua seeds `math.random` (`ge/main.lua`); nothing in `lua/vehicle/` or
  `lua/common/` does. Seed your own generator from GE if vehicle-side randomness matters.
- (2026-12-04, darks-tweaks) A UI app frame (`.ui-app-host`) clips its content; set `overflow: visible` on it if the
  app grows past its frame.
- (2026-12-04, darks-tweaks) UI apps with clickable controls set `"interactive": "required"` (or `"yes"`) in
  `app.json`; display-only apps use `"no"`.
- (2026-12-04, darks-tweaks) Text/number inputs in a UI app don't get keystrokes unless the app calls
  `setCEFTyping(true)` on focus and `setCEFTyping(false)` on blur (`ui/lib/int/beamng-core.js` `bngLinkInput`). The
  game sends `CEFTypingLostFocus` when it takes the keyboard back.
- (2026-12-04, darks-tweaks) A GE Lua reload forgets which UI apps are open: have the app re-announce itself to Lua
  every few seconds.
- (2026-12-04, darks-tweaks) Lua sends an empty table to the UI as `{}`, not `[]`: normalise lists in JS.
- (2026-12-04) An edited UI app's `app.js` showed up in game without F5 (seen once, in the UI edit menu): the game may
  reload changed UI files of unpacked mods by itself. Unverified outside the edit menu; F5 is the sure way.
- (2026-12-04) The UI is Chromium 150 via CEF (`BinLinux/libcef.so` in 0.40.6): modern JS, WebAssembly, WebGL2,
  workers, OffscreenCanvas as browser features. Nothing in the stock UI uses `.wasm`; GPU features depend on how the
  game renders the CEF layer (unverified). UI apps come in two kinds: AngularJS 1.x directives (`app.json` +
  `app.js`, most stock apps) and Vue 3 (the menus, some newer apps such as `topCenterApps/app.vue`; BeamNG.Earth's
  pages under `ui/ui-vue/mods/beamngEarth/`).

- (2026-12-04) Choosing a vehicle in the menu *replaces* the player's vehicle in place: the new one keeps the old
  object id (a Strato became an ETK with the same id), its vehicle VM starts fresh (our extensions gone). Watching
  the player's id for changes misses it; `onVehicleSpawned(vid)` fires for it (and for Ctrl+R).
- (2026-12-04) While the game is paused (menus, `simTimeAuthority.getPause()`), vehicle Lua stops sending: anything
  that times out on vehicle data should hold its last values while paused.

## BeamNG.drive: what a vehicle tells you about flight

- (2026-12-04) `electrics.values.airspeed` is **ground speed** (`obj:getGroundSpeed()`, `lua/vehicle/electrics.lua`
  ~line 416), and `electrics.values.altitude` is `obj:getAltitude()`, the world z. `airflowspeed` is
  `obj:getAirflowSpeed()`. The stock IndicatedAirspeed UI app shows `airspeed`, i.e. ground speed.
- (2026-12-04) Real airspeed needs the vehicle VM: air-relative velocity is `obj:getVelocity() - obj:getFlow()`
  (`getFlow()` = the air's velocity), and IAS ≈ forward component × `sqrt(obj:getDensityAtNode(0) / 1.225)`. This is
  how the Strato's controller computes its ASI. `obj:getEnvPressure()` / `getEnvTemperature()` exist too
  (`lua/vehicle/guistreams.lua` environment stream).
- (2026-12-04) Attitude: `obj:getRollPitchYaw()` and `obj:getRollPitchYawAngularVelocity()` in the vehicle VM;
  `obj:getDirectionVector()` (forward) and `obj:getDirectionVectorUp()`. The `sensors` UI stream carries roll / pitch
  / yaw and g forces (`sensors.gx2/gy2/gz2`).
- (2026-12-04) The stock `airplaneSurfaces` controller (`lua/vehicle/controller/airplaneSurfaces.lua`) turns
  `input.elevator/aileron/rudder` plus trim into `electrics.values.elevator/aileron/rudder` each `updateGFX`, which
  the plane's jbeam hydros read (`inputSource`). It also owns flaps / slats (`input.flap`, `flapChange`) and has
  `setTrimValue(axis, value)` and `toggleTrimMode()`. Both installed plane mods use it.

## Plane mods

- (2026-12-04) The planes' flight model is plain jbeam: lift / drag triangles (`liftCoef`, `stallAngle`, `dragCoef`)
  and hydros moving the control surfaces. No Lua flight model.
- (2026-12-04) Control sign conventions differ between plane mods: the Strato (vehicle `aerobatic`) binds
  "elevator up" to `input.event('elevator', -VALUE)`, the CL-215 binds "pitch up" to `+VALUE`. Anything that drives
  the controls (autopilot) needs a per-plane sign, or must find it out.
- (2026-12-04) Strato HMX-105 (vehicle `aerobatic`): main controller `vehicles/aerobatic/lua/controller/aerobatic.lua`.
  Electrics it publishes: `cust_airspeed` (needle angle, not knots), `heading` (`-obj:getDirection()` in degrees: the
  world frame, not true north), `accz` (g), `stall_warning` (0..1), `warning_light`, `fuel` / `fuelVolume`,
  `aero_power` / `battery_voltage` (its electrical bus), `throttle` (0..1; throttle is
  `electrics.values.throttle`, nudged by `throttle_change`), `rpm`. Overspeed warning at 220 kt IAS. The zip also has
  a stale `vehicles/aerobatic/aerobatic.lua` copy that jbeam doesn't load.
- (2026-12-04) CL-215: controller `cl215_controller.lua` publishes `airspeedAdjusted` (from ground speed),
  `vertSpeed` (smoothed, scaled for its needle), `pitch` (deg); twin engines (`rpmLeft/Right`, `throttleLeft/Right`,
  thrust via `targetThrustSettingIncrease/Decrease`). `custom_input.lua` handles gear and flaps (`electrics.flaps`).
- (2026-12-04) CL-215 spawns with engines off but not empty: 1000 of 2995 L per tank (`$startFuell` / `$startFuelr`,
  Tuning). Its controller reports fuel volume to `engineInfo` times `ignitionLevel > 0`, so the fuel display reads 0
  until the ignition is on. Start: V (`activateStarterMotor`: tap for ignition, hold to crank); per-engine ignition
  and starter actions exist (`left/rightIgnitionToggle`, `left/rightStarter`) but only work with the ignition on.
- (2026-12-04) CL-215 ships no `inputmaps/` (the Strato ships keyboard and xinput maps), so a gamepad does nothing
  on it until bound by hand in Options → Controls. Its `rightRudder` / `leftRudder` titles are swapped ("Rudder
  Left" / "Rudder Right"); dark's rudder binding ended up reversed.

## BeamNG.Earth

- (2026-12-04, darks-tweaks) The launcher copies its mod into `mods/unpacked/beamng_earth/` on every start: any edit
  there is lost. Fix things from a separate mod instead.
- (2026-12-04) Ctrl+L (GE Lua reload) reloads much of BeamNG.Earth too and takes a while. Reload just our extension
  from the Lua console instead (unload, then load: `extensions.load` alone does nothing when it's loaded).
- (2026-12-04, darks-tweaks) Add-ons page: installs the newest non-prerelease GitHub release that has the asset;
  refuses files without GitHub's SHA-256 digest; game folders must be at the zip's top.
- (2026-12-04) A BeamNG.Earth "add-on" is an ordinary mod zip, not code loaded inside BeamNG.Earth: the Add-ons page
  (`lua/ge/extensions/beamngEarth/addons.lua`) downloads the GitHub release asset and hands it to the game's mod
  manager (renamed into `mods/`, or `core_modmanager.updateZipMod` for an update), unloading the mod's extensions and
  reloading the UI around updates. Listed from a curated `addons.json` (TecnaGamer/BeamNG.Earth-data: id, kind
  `beamng-mod`, repo, asset regex, modFile) or added by the player with "Add from GitHub" (owner/name). Needs a
  public repo. Optional `beamngEarth_addon.json` declares options shown on BeamNG.Earth's Options tab
  (`api.addonOptions(id)`).
- (2026-12-04) BeamNG.Earth has a modding API for other mods: `rawget(_G, 'beamngEarth_api')`
  (`lua/ge/extensions/beamngEarth/api.lua`, v1.8 in BeamNG.Earth 1.10.1-beta). `api.ready()`, `api.pose()` → `{ lat,
  lon, alt (m; documented as over the ellipsoid, very likely MSL in practice, see below), heading (deg from true north), speed, ve, vn, vu, x, y, z }`,
  `api.toGame(lat, lon, h)` / `api.toGeo(x, y, z)`, GPS (`gpsSet`, `gpsSetRoute` up to 10 waypoints, `gps()`,
  `gpsRoute()`), `weather()`, `notify()`, `teleport()`, and events `onBeamNGEarthWorldReady`, `...Teleported`,
  `...Rebased` (also `api.on(event, fn)`). Use it rather than `beamngEarth_core._state()`.
- (2026-12-04) The world is a local ENU frame around an anchor that moves (a "rebase") once the player is 15 km
  (`rebase.DEFAULT_DISTANCE`, 2-16 km) from it. Game coordinates jump at a rebase: keep positions as lat / lon and
  convert again after `onBeamNGEarthRebased`. The frame's +y is true north only at the anchor (`anchor:northAt`):
  headings from the vehicle's direction vector are off by up to ~0.1° at 15 km, more at high latitudes. `pose()`
  corrects both.
- (2026-12-04) World z is not altitude: off the anchor a point at height h has z ≈ h − d²/2R (~18 m low at 15 km).
  Use `pose().alt` / `toGeo`.
- (2026-12-04) BeamNG.Earth's heights are very likely over mean sea level, not the WGS84 ellipsoid, whatever api.lua's
  comments say ("m over the WGS84 ellipsoid"). Evidence: on KAPA 17R's threshold `pose().alt` read 5,795 ft,
  OurAirports says 5,800 ft MSL; ellipsoid heights would have read ~5,745 (Denver's geoid is ~−17 m). `pose().alt`
  comes from the vehicle's physics position on the collision terrain, so mesh / collision differences don't enter.
  Likely mechanism (inferred, server code not read): its DEM is Mapterhorn (`dem/mapterhorn/` in its cache), built
  from orthometric sources (Copernicus GLO-30, national DEMs such as 3DEP), used as h directly. Not yet ruled out: a
  coincidental ~+17 m offset near Denver. Decisive check: VOBL (Bangalore) 09L/27R, published 2,960 ft at both ends,
  geoid ~−90 m: ~2,965 ft = MSL, ~2,670 ft = ellipsoid.
- (2026-12-04) BeamNG.Earth's weather sets a physical wind: `weather.lua` writes the real ground wind (gusts, lulls,
  direction swings) to `core_environment.setGroundWind` at up to 4 Hz, which calls `obj:setWind(x, y, z)` in every
  vehicle (`lua/ge/extensions/core/environment.lua` applyGroundWind). That's the air the physics flies in and, as far
  as the code shows, what `obj:getFlow()` returns, so IAS includes it (corrected 2026-12-04: an earlier note here said
  the wind was visual only; that was the cloud drift). One wind vector for the whole world: no wind gradient or
  turning aloft. Unverified in game: parked nose into the wind, IAS should read about the wind speed.
- (2026-12-04) Airport data: the launcher downloads OurAirports' `airports.csv` (~86k rows) and `runways.csv` (~50k)
  into its cache folder (outside the game's file system; see `CLAUDE.local.md`) and uses them itself. No airport or
  runway data reaches BeamNG.Earth's game Lua. We'll need our own way to get it into the game.
