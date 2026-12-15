# Quirks: BeamNG.drive: game and vehicle Lua

Extensions and reloading, the virtual file system (lowercase names), the log, the clock, spawning and placing vehicles, LuaSocket, engine-call costs.

- (2026-12-06) The game's clock: `core_environment.getTimeOfDay()` gives the LOCAL civil time (`time`, a day fraction
  with 0 = noon: local seconds = `((time + 0.5) % 1) * 86400`) and the local date (`year`, `month`, `day`).
  `core_solarTimeOfDay.getCivilOffsetHours(tod)` gives the UTC offset (`utcOffset` when set, else a guess from the
  longitude with a DST rule); UTC = local minus it, which can cross midnight. `play` false means the clock stands
  still: BeamNG.Earth's manual time mode (its sky.lua) leaves it off, its real mode writes `utcOffset` and plays at
  real speed. GE's `onUpdate(dtReal, dtSim, dtRaw)`: `dtSim` is 0 while paused and scaled in slow motion.
- (2026-12-15) A game update (0.40.6 to 0.41) disables mods on its first start: it moves them and the mods' data
  folders in the user folder (e.g. `beamng_flight_dev/flights`) into `<user folder>/<date>__v<old>__update_to_v<new>/`
  (`mods-disabled/` for zips) and **deletes symlinked unpacked mods** (the dev repo's links were gone, the repo
  itself untouched). After an update: link the dev copies again and move data back from that folder.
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
- (2026-12-05) Two vehicle extensions where one reads the other's per-frame result: the game doesn't promise which
  one's `updateGFX` runs first, and after a reload the reader can run before the writer has anything. Push instead:
  the producer calls the consumer with each new value (our probe calls `beamngFlight_ap.onProbe`), and the consumer
  keeps only a watchdog in its own `updateGFX`.
- (2026-12-04) Choosing a vehicle in the menu *replaces* the player's vehicle in place: the new one keeps the old
  object id (a Strato became an ETK with the same id), its vehicle VM starts fresh (our extensions gone). Watching
  the player's id for changes misses it; `onVehicleSpawned(vid)` fires for it (and for Ctrl+R).
- (2026-12-04) While the game is paused (menus, `simTimeAuthority.getPause()`), vehicle Lua stops sending: anything
  that times out on vehicle data should hold its last values while paused.
- (2026-12-08, #28) GE Lua can't reach the internet itself. LuaSocket outside 127.0.0.1 fails with `connect
  restricted` (plain HTTP too); there's no LuaSec (`require('ssl')` isn't found); `os.execute` is a stub (returns 0,
  runs nothing) and `io.popen` fails. The game's own libcurl (`core_online.download` / `apiCall` →
  `SecureComm.apiCall`) answers only paths on api.beamng.com: a full `https://` URL to any host, api.beamng.com
  included, never calls back (no log line either). So anything online goes through a program outside the game
  on 127.0.0.1, as BeamNG.Earth's server does.
- (2026-12-09, #95) In GE Lua `os.clock()` is a high-resolution wall clock, the same as `os.clockhp()` (two calls
  gave 45654.101356 and 45654.101360), not standard Lua's process CPU time: fine for time slices within a frame.
- (2026-12-04) GE Lua's `io.open` goes through the game's virtual file system: an absolute path outside it (a
  file in the home folder) reads as "No such file or directory", and `os.getenv('HOME')` is nil. Data from outside
  the game has to be put in a mod or the user folder first. `readFile(vfsPath)` read a 6.7 MB file in 7 ms; parsing
  117k tab-separated lines into a table each took ~400 ms, too much for one frame.
- (2026-12-04) `beamng.log` is written in batches: on disk it can trail the game by a minute or more. Wait (or ask
  through `dev/remote.py lua` for the state) before concluding a line is missing.
- (2026-12-06) `openWebBrowser(url)` (GE Lua, a C function; the UI's own links call it through engineLua) only opens
  allowed domains: github.com is refused, logged as `E|openWebBrowser| unable to open webpage due to domain filter:
  <url>`. The binary's strings suggest BeamNG's own domains (`beamng.com`, `github.com/BeamNG/`). A mod can't open its
  own docs on GitHub that way. `setClipboard(text)` (GE Lua) returns false and leaves the clipboard alone on the native
  Linux build (untested on Windows), and the UI's `navigator.clipboard` / `execCommand('copy')` didn't reach the system
  clipboard either (dark's test). So we show the address as text.
- (2026-12-07) `openWebBrowser`'s allow-list, tested from GE Lua on 0.40.6: opens `www.beamng.com` (repository
  pages, forum threads), `documentation.beamng.com`, `go.beamng.com`, `beamng.gmbh`, `youtube.com`,
  `store.steampowered.com`; refuses `github.com/<anyone but BeamNG>`, `*.github.io`, `steamcommunity.com`,
  `127.0.0.1`, `example.org`. It matches the host list next to the CEF settings in the binary (also spotify, ytimg,
  googlevideo, steamstatic, `github.com/BeamNG/`). It returned `false` for a refused address (allowed ones unchecked). The
  refusal's log line can show up seconds late (the log flushes in batches). A mod's page reachable from the game:
  its beamng.com repository page or forum thread (#75).
- (2026-12-07, #73) A new folder in `mods/unpacked/` isn't picked up while the game runs: the mod manager's file
  watcher skips `/mods/unpacked` (`core/modmanager.lua` `onFileChanged`) and only its start-up scan (`initDB`, at
  game start or Ctrl+L) mounts new unpacked folders. New files inside an already mounted folder show up at once
  (`FS:fileExists` true within seconds), and files from every mounted mod merge into one tree, so a plane profile in
  another mod's `lua/ge/extensions/beamngFlight/planes/` is found by ours.
- (2026-12-07, #12) A GE extension with unload mode `manual` outlives the level, but every scene object it made (and
  Materials, Forests, TSForestItemData) dies with it: calling a method on one after a level change errors "Attempted to
  call a function on an object that no longer exists". Drop held objects in `onClientEndMission` and make them again
  after `onClientStartMission` (lights.lua `levelEnded` / `levelStarted`).
- (2026-12-09, #107) LuaSocket in GE Lua, non-blocking TCP client: `settimeout(0)` then `connect` returns
  `nil, 'timeout'` while in progress (even on 127.0.0.1); `socket.select(nil, {c}, 0)` says when it's writable, and
  `c:getpeername()` nil then means refused. `receive(n)` with nothing waiting gives `nil, 'timeout', partial`: keep
  the partial data. Nothing blocks the frame (lua/ge/extensions/beamngFlight/companion.lua).
- (2026-12-10, #123) Starting a plane in the air from GE Lua: `veh:setClusterPosRelRot(veh:getRefNodeId(), x, y, z,
  0, 0, 0, 1)` moves it (the ref node to x, y, z; the unit quaternion keeps its attitude) and
  `veh:applyClusterVelocityScaleAdd(refNode, 0, vx, vy, vz)` replaces its velocity (scale 0 drops the old one; the
  game's spawn.lua uses it with a zero vector). The 737-100 placed at 3,658 m at 130 m/s on smallgrid flew at once
  (about 22 J of damage from the jolt), and our ALT + SPD caught its dive within about 30 s. Moving it back to the
  ground the same way set it down tilted and damaged it (6,863 J); the clean way back is the vehicle's own reset,
  `obj:requestReset(RESET_PHYSICS)` (vehicle Lua): the spawn point (its original transform, which a move like the
  above doesn't change), no speed, repaired.
- (2026-12-10) `core_vehicles.replaceVehicle(model, {})` spawns the new vehicle where the old one is and makes that
  its reset point, so swapping planes mid-air leaves a reset dropping it from the sky (it also ignores `opt.pos`).
  `spawn.safeTeleport(veh, pos, rot)` (resets the vehicle there) moves the reset point; the map's spawn point is
  `spawn.pickSpawnPoint('player')`. The test pilot does this before every plan.
- (2026-12-07, #79) A vehicle being respawned or reloaded (Ctrl+R, `core_vehicle_manager.reloadVehicle`) reads a
  huge velocity from the GE object (`veh:getVelocity()`) for a frame: about 36 km/s once, with the plane parked. A
  physics reset (`obj:requestReset`) didn't do it. Anything derived from GE velocity (our `world` source's gs) needs a
  plausibility check or a short hold after `onVehicleSpawned`.
- (2026-12-07, #59) Replacing an extension's `onUpdate` at runtime (`ext.onUpdate = f`) had no effect: the game keeps
  the hook functions it found at load. To sample something every frame from a test, wrap a function that our own
  code looks up each frame instead (e.g. `package.loaded['beamngFlight/lights'].update`, called by the core).
  Frame metrics per phase: `Engine.Debug.getLastPerformanceMetrics(t)` (`FPSLimiter` = idle under the cap,
  `Render`), `VariableRegistry.get('$fps::waitForGPU', -1)`; average over a few seconds, one call is noise.
- (2026-12-10, #120) The game lowercases the names of folders and files it creates through its file system
  (`FS:directoryCreate`, `io.open(..., 'w')`): `/beamngFlightDev/flights/` became `beamngflightdev/flights/` and a
  label `12000FT` became `12000ft` on disk. Keep generated names lowercase, or a name kept in Lua won't match the
  directory listing.
- (2026-12-10, #101) Reading works the same way: the game's file system looks names up in lowercase, so on Linux a
  file a player saved with capitals in its name (`KYKM-CYLW.lnmpln`) is listed by `FS:findFiles` but `FS:fileExists`
  is false and `readFile` returns nil; `io.open` and `FS:renameFile` fail on it too. Spaces are fine. A file the
  player puts in a folder for us has to be named in lowercase (presumably not an issue on Windows, whose file system
  ignores case: unchecked). Known on BeamNG's side: their Linux FAQ thread and forum reports (mod zips and vehicle
  configs with capitals not found). Their fix is a case-insensitive user folder: ext4 with casefold, which the game
  turns on for a new user folder when the partition supports it (BeamNG docs, "Steam Deck and Linux Issues",
  "Using ext4 casefold for the user folder"). Not possible on other file systems (btrfs has no casefold). For
  Little Navmap plans, `extras/lnm-plans-to-beamng.py` copies them in under lowercase names.
- (2026-12-06) `beamng.log` can lose lines from the middle of a long session: after ~1.6 h of flying, the lines from
  about 2500 s to 5500 s of game time were gone while the game kept appending to the same file (earlier and later
  lines intact; cause unknown). Read the log right after a test rather than at the end of the session.
  Cause found (2026-12-06): the game keeps at most 15000 lines; on reaching that it writes `The maximum of 15000 logs
  was reached. The last 25% beyond this point got cut` and drops a block of older lines. Our autopilot's trace (twice a
  second, now behind a Mod Dev Tools switch) and BeamNG.Earth's `Failed to create resource ... TOWN*.DDS` errors filled
  it. A tool tailing the log sees the file shrink.
- (2026-12-09, #111) Engine calls from GE Lua, measured while moving work onto our frame scheduler: making a TSStatic
  (createObject, shape, register, position) ~0.4 ms each, even from a pool of hidden ones; a material's
  `flush()` + `reload()` ~0.15 ms; a Forest item ~5 us. Showing a few hundred hidden TSStatics at once took ~11 ms in
  one frame. Parsing in small slices still gives one ~15 ms slice now and then at a different place each run, with
  more of them when big tables grow as they fill (sizing them up front with LuaJIT's `table.new` left fewer): the
  heap's work, not ours.
