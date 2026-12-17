# Quirks: BeamNG.Earth

Its launcher and add-ons, the modding API, ground heights and map tiles, the world frame (rebase, z vs altitude), weather and wind, traffic, airport data, its folders, CPU use and profiler.

- (2026-12-04, darks-tweaks) The launcher copies its mod into `mods/unpacked/beamng_earth/` on every start: any edit
  there is lost. Fix things from a separate mod instead.
- (2026-12-04) Ctrl+L (GE Lua reload) reloads much of BeamNG.Earth too and takes a while. Reload just our extension
  from the Lua console instead (unload, then load: `extensions.load` alone does nothing when it's loaded).
- (2026-12-04, darks-tweaks) Add-ons page: installs the newest non-prerelease GitHub release that has the asset;
  refuses files without GitHub's SHA-256 digest; game folders must be at the zip's top.
- (2026-12-07) Add-ons page, Releases tab (`ui/ui-vue/mods/beamngEarth/EarthAddons.vue`): lists every release,
  pre-releases included and marked "· pre-release", with their notes; so a dev build's notes are seen by players even
  though the page won't install it (write them for players). Each version also gets a "Reviewed by BeamNG.Earth" badge
  only once they've looked at it: a new stable release shows as unreviewed until then.
- (2026-12-04) A BeamNG.Earth "add-on" is an ordinary mod zip, not code loaded inside BeamNG.Earth: the Add-ons page
  (`lua/ge/extensions/beamngEarth/addons.lua`) downloads the GitHub release asset and hands it to the game's mod
  manager (renamed into `mods/`, or `core_modmanager.updateZipMod` for an update), unloading the mod's extensions and
  reloading the UI around updates. Listed from a curated `addons.json` (TecnaGamer/BeamNG.Earth-data: id, kind
  `beamng-mod`, repo, asset regex, modFile) or added by the player with "Add from GitHub" (owner/name). Needs a
  public repo. Optional `beamngEarth_addon.json` declares options shown on BeamNG.Earth's Options tab
  (`api.addonOptions(id)`).
- (2026-12-08, #28) BeamNG.Earth's API has no URL fetch, and no server message does a generic one. But its add-on
  list has a second kind, `companion`: one Python file from a GitHub release, installed into `<data>/addons/<id>/`
  and run by BeamNG.Earth's own Python 3.12 (`BeamNG.Earth --run-addon FILE ARGS`; it bundles certifi, so urllib
  HTTPS works), started / stopped / autostarted from the Add-ons page, ending with the server, output in `run.log`.
  Options (`run.args`, `options` with `arg` / `env`) and a local test list, `<data>/addons/local.json`, before it's
  listed. One file only: no pip packages beyond what their bundle has. Spec: BeamNG.Earth's `docs/ADDONS.md`
  ("Programs beside the game"). Live GPS (Leopri2008) is one. Game Lua can talk to it on 127.0.0.1 (LuaSocket).
- (2026-12-08, #48; BeamNG.Earth 1.11.3, native Linux) A companion's Python (`--run-addon`) is a frozen CPython
  3.12.16 with `ctypes`, `ssl`, `certifi`, `asyncio`, `threading`, `subprocess`, `sqlite3`, but without `audioop`
  and `wave` (stripped). Its ctypes loads the system's sound libraries (PipeWire, Pulse, ALSA; Opus here, not
  guaranteed). Moving data costs little (BeamNG.drive 0.40.6, 60 fps): companion <-> GE Lua over TCP 127.0.0.1 ran
  at 250-316 MB/s in and 72 MB/s out for ~1.5 ms of each frame; Lua -> UI (guihooks or executeJS, base64) ~5-7 ms of
  Lua per MB a frame, nothing lost, frame rate held up to ~256 KB a frame; the UI's requestAnimationFrame (so UI ->
  Lua calls made from it) runs at half the game's frame rate. Numbers and how to rerun: dev/companion_probe/README.md.
- (2026-12-04) BeamNG.Earth has a modding API for other mods: `rawget(_G, 'beamngEarth_api')`
  (`lua/ge/extensions/beamngEarth/api.lua`, v1.8 in BeamNG.Earth 1.10.1-beta, v1.13 in 1.11.0-beta). `api.ready()`, `api.pose()` → `{ lat,
  lon, alt (m; documented as over the ellipsoid, very likely MSL in practice, see below), heading (deg from true north), speed, ve, vn, vu, x, y, z }`,
  `api.toGame(lat, lon, h)` / `api.toGeo(x, y, z)`, GPS (`gpsSet`, `gpsSetRoute` up to 10 waypoints, `gps()`,
  `gpsRoute()`), `weather()`, `notify()`, `teleport()`, and events `onBeamNGEarthWorldReady`, `...Teleported`,
  `...Rebased` (also `api.on(event, fn)`). Use it rather than `beamngEarth_core._state()`.
- (2026-12-05) BeamNG.Earth 1.11.0-beta (API 1.13) adds `api.groundHeight(x, y)` (game coordinates; the terrain
  block's height near the player, the far field's drawn land past it; nil until known: ask again a frame later) and
  `api.fromOldFrame` / `fromOldFrameDir` to carry kept game coordinates across the last rebase. Their `has()` names
  are `groundHeight` and `frameChange` (not `fromOldFrame`). `onBeamNGEarthRebased` now also gives `distance` (m
  between the origins). Checked in game: `pose().z - groundHeight(pose().x, pose().y)` = height above ground.
- (2026-12-06) `api.groundHeight` past the loaded terrain block comes from a 16 m grid of heights fetched from
  BeamNG.Earth's server (`ground.lua` `M.CELL`): each new cell returns nil for a few frames until answered. In flight
  that's several gaps a second (a radar altitude flickered at ~50 m/s; ~1/3 of calls waited). Asking for a point ahead
  of the plane each frame gets the cells fetched in time; we also hold the last height up to 1 s (`sources/earth.lua`).
- (2026-12-06, #32) `api.groundHeight` costs 4 lattice corners per new point past the block (bilinear), asked at
  most ~2000 corners a second for every caller together (`ground.lua` ASK_PER_S; past it: nil, counted as `capped`
  in `api._groundStats()`), and keeps 60000 corners, then drops all. A grid that moves with the plane never fills;
  one locked to lat / lon does (576 points 1 km apart in ~3 s; a pass over known points ~0.7 ms). `api.toGame(lat,
  lon, 0)` gives z = -d^2 / 2R (the curvature drop), so ground elevation = groundHeight - that z, comparable with
  pose().alt.
- (2026-12-06, #32) BeamNG.Earth's world map tiles: `beamngEarth_settings.mapTiles({{z, x, y, layer}, ...})`
  (internal, no API yet) returns the keys of tiles whose file is there and asks its server for the rest; paths from
  `mapTilePath(layer, z, x, y)` under `/temp/beamngEarth/maptiles2/`, layers `sat` (imagery; `satp` = a stand-in),
  `map` (EOX terrain light), `labels`; slippy-map z / x / y up to z 18. It keeps one list for the server, so two maps
  asking (ours, its pause-menu map, its in-vehicle map) cancel each other's. A UI canvas draws the files with `new
  Image()` at that path; `toDataURL` still works after (not tainted).
- (2026-12-05) BeamNG.Earth 1.11's per-model wind scaling (`trafficwind.lua`) only touches the game's
  `simple_traffic` cars (`factorFor` returns 1 for every other jbeam): planes get the full wind. Its weather "Off"
  mode is `weatherMode = 'manual'`: BeamNG.Earth stops writing the wind and the game's own Time & Weather settings
  apply. Live air traffic (`beamngEarth_airtraffic`, off by default) is internal only, not in the API (for #34: ask
  for it in the API rather than read the module).
- (2026-12-06) The closest thing to a traffic API is `beamngEarth_airtraffic.mapItems()` (1.11.1), what its own maps
  poll: per aircraft `{ h (hex id), lat, lon, trk (deg), alt (ft baro, nil on the ground), gs (kt), f (flight),
  t (type), g (on the ground), o, d }`, empty while the feature is off (`.enabled`). No underscore, but not in
  ADDONS.md either. It came from devo343's standalone Live Air Traffic add-on (extension `liveAirTraffic`, which
  BeamNG.Earth now detects and offers to turn off); that add-on isn't on GitHub (BeamNG.Earth PR #1580 had no code).
- (2026-12-04) The world is a local ENU frame around an anchor that moves (a "rebase") once the player is 15 km
  (`rebase.DEFAULT_DISTANCE`, 2-16 km) from it. Game coordinates jump at a rebase: keep positions as lat / lon and
  convert again after `onBeamNGEarthRebased`. The frame's +y is true north only at the anchor (`anchor:northAt`):
  headings from the vehicle's direction vector are off by up to ~0.1° at 15 km, more at high latitudes. `pose()`
  corrects both.
- (2026-12-05) Fast jets get a noticeable hitch at each rebase (the world grid reset), in BeamNG.Earth's own code,
  not ours. The faster the plane, the more often it rebases (one per ~15 km), so it shows most on jets. Not
  investigated yet (#43).
- (2026-12-06) BeamNG.Earth's in-game CPU core limit doesn't hold while the world loading is behind: its server's
  "load boost" / "catch-up boost" (logged in its server.log, `earthd: catch-up boost on (127 mph; ...)`, then "more
  cores (behind for 10 s)") widens its workers' CPU affinity onto the game's cores until it catches up. Flying fast
  keeps it behind, so it likely competes with the game exactly then (a suspect for #43). A cap outside it (e.g. a
  cgroup CPU quota on the server's processes) holds; the game's own processes must stay outside that cap.
- (2026-12-05) `pose().vu` is the flat world's vertical velocity (`pl.vz`), not the climb rate over the curved Earth.
  With h = z + d²/2R, the true rate is vu + (x·ve + y·vn)/R (x, y: the position in the frame, whose origin is the
  anchor). Checked in game: alt − z matched d²/2R to 1 mm. It matters fast and far from the anchor: at 950 m/s
  (Mach 2.7, 48,000 ft) the world loading fell behind ("Loading 16%"), rebases stopped keeping up, d grew past 44 km
  and the two rates differed by 6.7 m/s.
- (2026-12-16) The frame of a rebase, `pose()`'s velocities spike: they're the GE `veh:getVelocity()`, the frame's
  change of position, so they hold the move (z drops d²/2R, x / y the rebase distance) for exactly one frame; the
  vehicle VM's `obj:getVelocity()` stays clean. Measured with `beamngFlightDev_rebaselog` (#117).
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
- (2026-12-06) BeamNG.Earth's Real sky (its default) keeps the level's TimeOfDay on the real clock: `play` on,
  `dayLength` 86400, re-synced to real UTC every 30 s (`beamngEarth_sky.sync`). The game's clock stops while paused
  and runs slow in slow motion, then jumps to real time at the next re-sync (+11.5 s after a 10 s pause). Time spans
  of the flight must come from `dtSim`, never from differences of `getTimeOfDay()`. In its Manual sky the clock is
  the game's alone. (#57)
- (2026-12-09, #61, #107) BeamNG.Earth's weather is only ever the weather at the player: its server (compiled, no
  source in the AppImage) sends Open-Meteo's current conditions at the player every 10 min or 25 km (`weather.lua`
  header); nothing asks it for another place. Its internal message (`beamngEarth_weather.current()`) has more than
  `api.weather()`: wind direction (`wind.fromDeg`), dew point (`dewC`), surface pressure at the weather point's ground
  (`pressureHpa`, `elevM`), cloud cover per level (`cover.low/mid/high`, %) and the cloud base (`baseM`, `baseAglM`).
  For airport weather we use real METARs through our companion instead (docs/feature-specs/companion.md), so the
  world's weather and the ATIS can disagree.
- (2026-12-09) BeamNG.Earth has two folders: its data folder, always `~/.cache/beamng-earth/` (Windows:
  `%LOCALAPPDATA%\beamng-earth`; `apppaths.data_dir`), holding `app.json`, logs and the add-ons (`addons/`: installed
  companions and the local list `addons/local.json`); and its download cache, the setting `cacheDir` in `app.json`
  (the default is the same folder), holding the airport data and the add-ons page's GitHub answers (also an `addons/`
  folder, of hashed `.json` files: not where the local list goes).
- (2026-12-09, #107; BeamNG.Earth 1.11.3, its `server/addons.py` at the tag) "Add from GitHub" on the Add-ons page
  makes one entry per repository from its newest stable release (pre-releases skipped): a game mod if it has any
  `.zip`, a companion only if it has a `.py` and no `.zip`; pasting a repository already listed opens that entry. The
  curated and local lists key entries by id, so two entries may name one repository.
- (2026-12-09, #107) A companion run by BeamNG.Earth's Python can use several cores: `sys.executable` is the
  BeamNG.Earth program (frozen, `sys.frozen` true), `multiprocessing` works with spawn, fork and forkserver, and the
  companion can start itself again (`sys.executable --run-addon <file> --worker`). Measured on Linux, 16 cores: 4
  CPU jobs took 1.80 s in 4 threads (the GIL), 0.79 s as 4 spawned or self-started processes, 0.49 s forked; a process
  costs ~0.3 s to start. Windows untested (spawn only there).
- (2026-12-09, #61) OurAirports often lists an airport's weather broadcast twice on one frequency, as ATIS and as ASOS
  (KORD 135.400, KDPA 124.800: the automated station speaks there while the tower is closed). radio.lua keeps one
  station per airport and frequency, the ATIS.
- (2026-12-09, #111 test) Flying low and fast over a dense area BeamNG.Earth hasn't cached (Chicago, ~111 mph near
  KORD), the game dropped to ~15-30 fps while our part stayed ~2 ms a frame: the main thread was busy (~92% running,
  little waiting for a core), BeamNG.Earth's own "perf drop" log line named its roads (~145 ms over 5 s) and sea +
  trees (~139 ms) as it loaded the next block, and the engine counted ~16.5 ms of GE Lua plus ~5 ms of Lua GC a
  frame. Denver, already cached, runs well. BeamNG.Earth's in-game loading wasn't built for 100-300 mph near the
  ground; a pass on it later, #112.
- (2026-12-10, #112) BeamNG.Earth's opt-in profiler (`beamngEarth/profiler`, `beamngEarth/frameprofile`) times the
  engine's phases and its own scopes per frame (core.lua's `mark(...)`: world, far, sea+trees, net, draw, ...). Its
  window is drawn inside its `draw` scope (`drawUi`), and while open it cost ~30 ms a frame plus extra Lua GC (frames
  24 -> 66 ms): subtract it, or collapse it (`setCompact(true)`). Recipe: docs/TESTING.md "Performance".
- (2026-12-15, #149) In BeamMP: a plane put in the air far off the block loses its speed to the drop hold (#153); other
  players' heights are in our flat frame, curvature lower than their altitude (70 m at 30 km). beammp-research.md.
