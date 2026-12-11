# Quirks and findings

Things about BeamNG.drive, its Lua/UI, plane mods and BeamNG.Earth that aren't obvious. Add to this as you go; date
entries. Entries marked *(darks-tweaks)* were learned there and copied here.

## BeamNG.drive: mods, Lua, UI

- (2026-12-06) The game's clock: `core_environment.getTimeOfDay()` gives the LOCAL civil time (`time`, a day fraction
  with 0 = noon: local seconds = `((time + 0.5) % 1) * 86400`) and the local date (`year`, `month`, `day`).
  `core_solarTimeOfDay.getCivilOffsetHours(tod)` gives the UTC offset (`utcOffset` when set, else a guess from the
  longitude with a DST rule); UTC = local minus it, which can cross midnight. `play` false means the clock stands
  still: BeamNG.Earth's manual time mode (its sky.lua) leaves it off, its real mode writes `utcOffset` and plays at
  real speed. GE's `onUpdate(dtReal, dtSim, dtRaw)`: `dtSim` is 0 while paused and scaled in slow motion.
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
- (2026-12-04) An edited UI app's `app.js` shows up in game without F5: the game reloads changed UI files of unpacked
  mods by itself (`lua/ge/extensions/ui/uiMods.lua` onFilesChanged → `UiAppsChanged`). Seen in the UI edit menu and,
  confirmed later the same day, in normal play. F5 is still the sure way when in doubt.
- (2026-12-04) The UI is Chromium 150 via CEF (`BinLinux/libcef.so` in 0.40.6): modern JS, canvas 2D, OffscreenCanvas.
  Not in the game's UI page: Workers, WebAssembly (#27 below) and WebGL: `getContext('webgl2')` and `('webgl')` both
  return null (tested 2026-12-04, native Linux). The game starts CEF's GPU process with `--use-gl=disabled` and
  `--disable-gpu-compositing` (seen in the running processes' command lines), so the UI has no GPU: canvas 2D is drawn
  in software (`--enable-gpu-rasterization` is set but has no GL to use). Windows unchecked. 2,000 random lines on a
  1024 x 1024 canvas took 17 ms; the MFD map (400 airport symbols, labels, runways) draws in 1.6 ms at 562 x 361. Nothing in the stock UI uses `.wasm`; GPU features depend on how the
  game renders the CEF layer (unverified). UI apps come in two kinds: AngularJS 1.x directives (`app.json` +
  `app.js`, most stock apps) and Vue 3 (the menus, some newer apps such as `topCenterApps/app.vue`; BeamNG.Earth's
  pages under `ui/ui-vue/mods/beamngEarth/`).
- (2026-12-04, #6) A Vue UI app is an `app.vue` next to the `app.json` (which still needs `domElement` and
  `directive`): `lua/ge/extensions/ui/apps.lua` finds it (`hasAppVue`, `vueFile`) and the host
  (`ui-vue/src/modules/apps/components/AppHost.vue`) renders it *instead of* `app.js` when both exist. The `.vue` is
  compiled in game at run time, no build step: `<script setup>`, scoped and SCSS styles, imports of `vue`, the game's
  `@/...` modules and the app folder's own `.vue` / `.js` files (`ui/ui-vue/mods/README.md`). The `"vue": true` key in
  some stock `app.json` files isn't read by anything. GE events (`guihooks.trigger`) arrive through `useEvents()` from
  `@/services/events` (`events.on(name, data => ...)`, removed on unmount); Lua calls through
  `useBridge().api.engineLua(str)` from `@/bridge`. Text inputs get keystrokes with the `v-bng-text-input` directive
  (`import { vBngTextInput } from "@/common/directives"`), which does the setCEFTyping dance and blurs on
  `CEFTypingLostFocus`. Auto-reload on file change works for every file in the app's folder (uiMods `fileMatchesApp`):
  the app is remounted, state starts over. The host div is still `.ui-app-host` (absolute, clips; interactive apps
  take pointer events), so the same cover-the-screen override works. Vue apps log as
  `CEF.MainGEUI#/ui/modules/apps/<App>/app.vue:<line>` in `beamng.log`.
- (2026-12-06, #45) A Vue app's files can live in subfolders of the app folder (`app.json` and `app.vue` stay at
  its top): relative imports work both ways (`./mfd/mfd.vue`, `../shared/common.js`), a module imported under two
  different relative paths is still one instance (common.js ran once), and editing a file in a subfolder reloads the
  app live like one at the top.- (2026-12-04, #29) In the game's UI a real double-click doesn't fire `dblclick` (a single click does fire `click`); the
  game times its own (`ui-vue/src/common/directives/BngDoubleClick.js`: two clicks within 300 ms). Time two clicks
  yourself. Mouse wheels differ: one notch is one event of 100 or 120 px (or 3 lines) by system; don't count a notch
  as 100 px. GE Lua can run JS in the UI page with `be:executeJS(str)` (handy for tests: click an element, log
  the result with `console.log`, which lands in `beamng.log`). To see a canvas: `toDataURL('image/jpeg')`, logged in
  2,000-character chunks (one long line gets cut in the log), joined and decoded outside the game.

- (2026-12-04) GE Lua can draw Dear ImGui windows (`ui_imgui`, `im.Begin(...)`): BeamNG.Earth's profiler
  (`lua/ge/extensions/beamngEarth/profiler.lua`) is one. They're drawn by the game's renderer, not the UI's GL-less
  browser, so they're an option for heavy displays. They stay inside the game window (dark checked: the profiler can't
  be dragged out). The bindings include multi-viewport (`GetConfigFlagsViewportsEnable`, `SetNextWindowViewport`,
  `lua/common/extensions/ui/imgui_luaintf.lua`), which would allow separate OS windows, but whether the game turns
  viewports on is unchecked.

- (2026-12-05) Two vehicle extensions where one reads the other's per-frame result: the game doesn't promise which
  one's `updateGFX` runs first, and after a reload the reader can run before the writer has anything. Push instead:
  the producer calls the consumer with each new value (our probe calls `beamngFlight_ap.onProbe`), and the consumer
  keeps only a watchdog in its own `updateGFX`.
- (2026-12-04) Choosing a vehicle in the menu *replaces* the player's vehicle in place: the new one keeps the old
  object id (a Strato became an ETK with the same id), its vehicle VM starts fresh (our extensions gone). Watching
  the player's id for changes misses it; `onVehicleSpawned(vid)` fires for it (and for Ctrl+R).
- (2026-12-04) While the game is paused (menus, `simTimeAuthority.getPause()`), vehicle Lua stops sending: anything
  that times out on vehicle data should hold its last values while paused.
- (2026-12-04) The UI's browser can't reach outside URLs, localhost included: a `fetch` to `http://127.0.0.1:…`
  is cancelled (`beamng.log`: `E|OnBeforeResourceLoad| Resource cancel URL=…`). GE Lua has LuaSocket
  (`require('socket')`), so a local UDP or TCP listener in GE works (our dev remote does that). The game's own
  external UI server (`ui_extApp`, setting `externalUI2`) would also take Lua from outside, but listens on all
  addresses (port 8084): not for development use.
- (2026-12-08, #28) GE Lua can't reach the internet itself. LuaSocket outside 127.0.0.1 fails with `connect
  restricted` (plain HTTP too); there's no LuaSec (`require('ssl')` isn't found); `os.execute` is a stub (returns 0,
  runs nothing) and `io.popen` fails. The game's own libcurl (`core_online.download` / `apiCall` →
  `SecureComm.apiCall`) answers only paths on api.beamng.com: a full `https://` URL to any host, api.beamng.com
  included, never calls back (no log line either). So anything online goes through a program outside the game
  on 127.0.0.1, as BeamNG.Earth's server does.
- (2026-12-08, #28) Speech: the UI browser has `window.speechSynthesis`, but on the native Linux build it lists
  0 voices (so nothing would speak); untested on Windows, where Chromium normally uses the system's voices. Lua can
  play sound files through an `SFXEmitter` given a `fileName` (BeamNG.Earth's ambience.lua does).
- (2026-12-08, #61) The UI browser runs Web Audio (`AudioContext` state `running`, 48 kHz) but has no WebAssembly
  (`typeof WebAssembly` is undefined); plain JS is JIT-fast (one resonator over 20 s of 22 kHz audio: 26 ms; GE
  LuaJIT: 3 ms). So a synthesizer in JS or Lua is fast enough, but WASM builds (espeak-ng's) won't load. Web Audio
  plays through the browser's output, outside the game's volume sliders.
- (2026-12-09, #95) Emscripten-compiled C runs very slowly in the UI browser. espeak-ng built to plain JS
  (`-sWASM=0`, which is wasm2js output: large functions over typed arrays) synthesizes at about 0.35 s of UI-thread
  time per second of speech in game, against 0.013 s in Node 22 (about 25 times slower); optimization levels (-O1 to
  -Oz) make no difference. A plain JS loop is about 5 times slower there than in Node (2e7 integer steps over an
  Int16Array: 866 ms against 165 ms). It's synchronous, so the whole UI stalls while it runs. The module loads fine
  through `import()` (1.76 MB, 140 ms; from `executeJS` the URL needs `location.origin`, `local://local`).
- (2026-12-09, #95) The UI page refuses `fetch` of a `data:` URL ("TypeError: Failed to fetch"), so base64 can't be
  decoded that way. `Uint8Array.fromBase64` exists there (Chromium 150) and decodes natively; `decodeAudioData` then
  takes a WAV made in Lua (speech.lua sends one per spoken item). GE Lua's LuaSocket `mime.b64` encodes it (C).
- (2026-12-09, #95) In GE Lua `os.clock()` is a high-resolution wall clock, the same as `os.clockhp()` (two calls
  gave 45654.101356 and 45654.101360), not standard Lua's process CPU time: fine for time slices within a frame.
- (2026-12-08, #61) Web Audio from the UI is heard in game (tested by ear, native Linux, BeamNG.drive 0.40.6, BeamNG.Earth 1.11.3): it's its own OS audio
  stream ("Chromium", from BeamNG.drive.x64), beside the game's FMOD stream ("FMOD Audio"). It ignores the game's
  master volume and keeps playing while the game is paused. Lua can read the volume settings
  (`settings.getValue('AudioMasterVol')`, `'AudioIntercomVol'`, ...) to follow them by hand.
- (2026-12-09, #97) The UI's Web Audio decodes an Ogg Opus file from our mod: `fetch('/ui/modules/apps/<App>/x.ogg')`
  (a VFS path from the root) then `decodeAudioData` (a 15 KB, 9.5 s clip, 16 kHz mono). A new `AudioContext` starts
  `running` with no click needed. An app's module is evaluated again when the app remounts (its files edited), so an
  `AudioContext` it made keeps playing under the new one unless it's closed: keep it on `window` and close the old
  one first (radio/radio.js).
- (2026-12-08, #48) The UI's browser can't open a microphone (BeamNG.drive 0.40.6, BeamNG.Earth 1.11.3): `navigator.mediaDevices` lists the audio inputs, but
  `getUserMedia({audio: true})` is refused (`NotAllowedError: Permission denied`). A WebSocket to 127.0.0.1 never
  opens either (no event, no cancel line in the log), like `fetch` (2026-12-04). So voice in or out of the game goes
  through a program beside it, talking to GE Lua over LuaSocket on 127.0.0.1.
- (2026-12-08, #61) The game's mixer (BeamNG.drive 0.40.6) has an Intercom channel (`AudioIntercomVol`, its own slider in the audio
  options, default 0.8; `core/settings/audio.lua`) made for the rally co-driver's pacenotes:
  `Engine.Audio.intercomPlayPacenote({filename = ...})` plays a sound file on it and returns a channel id,
  `Engine.Audio.intercomStopPacenote(id)` stops it (`gameplay/rally/audioManager.lua`). Whole files only.
- (2026-12-04) GE Lua's `io.open` goes through the game's virtual file system: an absolute path outside it (a
  file in the home folder) reads as "No such file or directory", and `os.getenv('HOME')` is nil. Data from outside
  the game has to be put in a mod or the user folder first. `readFile(vfsPath)` read a 6.7 MB file in 7 ms; parsing
  117k tab-separated lines into a table each took ~400 ms, too much for one frame.
- (2026-12-04, #27) Mod UI code runs without any UI app on screen: `ui/ui-vue/mods/<mod>/index.js` exporting
  `onLoad` / `onUnload` is an entry point (`<game>/ui/ui-vue/mods/README.md`; found by
  `lua/ge/extensions/ui/uiMods.lua`, rescanned on `UiModsChanged`). It can call GE Lua with
  `window.bngApi.engineLua(str)`. But the UI page (`local://local/ui/entrypoints/main/index.html`, where every app
  lives too) has the Content Security Policy `worker-src 'none'`: every Web Worker (file, `blob:`, `data:`) is
  blocked ("violates the following Content Security Policy directive"; the error event has no message). And
  `WebAssembly` is not defined there. Both are set by the game, not the HTML. No `SharedArrayBuffer`. So UI JS is
  one thread, shared with every app. `fetch` of a mod file works but is slow: 8.8 MB took 2.6 s (Lua `readFile` 7 ms);
  JS parsed it in 81 ms.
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
- (2026-12-07, #10) The UI app picker's image is `app.png` next to `app.json` (the game's own are screenshots of the
  app, mostly 1000x560); `app2.png` and `app3.png` add more previews, and `mockdata/snapshot.json` gives an app sample
  data (game `lua/ge/extensions/ui/apps.lua` `getAvailableAppList`). A new `app.png` showed at once in the picker's
  list but as "MISSING PREVIEW" in its big grid until a restart.
- (2026-12-07, #9) `position: fixed` inside a UI app isn't fixed to the window: an ancestor in the game's apps overlay
  (`.overlay-item`) has a CSS transform, so fixed is relative to the overlay's frame, which is inset from the window
  by the UI safe zone (19 px on each side at 1967 x 1054). A full-screen app that sets its host to
  `fixed; left: 0; top: 0` ends up that far off and short; measure the host's `getBoundingClientRect()` and shift it
  back (app.vue `cover`). Read by walking the ancestors through `be:executeJS`. The safe zone is a player setting
  (`Engine.UI.safeAreaNormalized()`), set by the game's `ui-vue/src/App.vue` as `--safezone` (px) on the document's
  root and used as padding on every side; wide screens are counted as 16:9 for it. We let instruments go past it
  and offer its edges as snap lines (layout.js `readScreen`).
- (2026-12-07, #9) An interactive app's frame takes every click inside its box, empty parts included, and the apps
  stack in the layout's order (`.overlay-item`s, all `z-index: 1`), so a later app's empty box hides an earlier
  app's controls. An Angular app's element sits in a `.ui-angular-app-slot` inside the host, which takes clicks too:
  set `pointer-events: none` on each wrapper up to `.ui-app-host` and `auto` on the parts that should click (Mod Dev
  Tools' app.js). Ours goes above the others (`z-index` on its `.overlay-item`) while editing the layout.
- (2026-12-07, #9) To read something from the UI page in a test, have the JS hand it back to Lua:
  `be:executeJS([[bngApi.engineLua('probe=' + JSON.stringify(JSON.stringify(x)))]])`, then read `probe` with a
  second Lua call. `console.log` from executeJS does reach `beamng.log`, but the log is written in bursts and can lag
  by a minute or more.
- (2026-12-07, #9) Edited input action files (`lua/ge/extensions/core/input/actions/*.json`) and the mod's
  `settings/inputmaps/*.json` were picked up while the game ran: a new action and its default key showed up in
  `core_input_actions.getActiveActions()` and `core_input_bindings.bindings` without a restart.
- (2026-12-07, #59) `bngApi.engineLua(code, callback)`: with a callback, the game runs
  `guihooks.trigger("onBNGAPICallback", id, <code>)`, so `code` must be one Lua expression (`a and { x = a.f() }`);
  statements (`local x = ... return x`) are a syntax error in the log ("while executing this line") and the callback
  never comes. Without a callback, statements are fine.
- (2026-12-07, #84) Game messages (`ui_message`) show only through a UI app in the layout: `topLeftApps` hosts the
  Messages app (and tasks, scoreboards, drag info), so a layout without it shows no messages at all. `inputHints` is
  the control hints. `ui_appLayouts.createLayout{ title, type, apps }` writes a new layout (file name from the title,
  lowercased, `_2`, `_3` added when taken).
- (2026-12-08, #89) Menus since 0.40 go through the game's router: `extensions.ui_router.navigate(route, params)`
  returns `{ success, reason, data }`; routes in `<game>/lua/ge/extensions/ui/router/routes/` (in a level, the pause
  menu's: `pause.mods.details` with `{ modId }` opens a mod's repository page, Esc returns to the game). The older
  way, `core_repository.uiShowMod(modId)` (what the website's "open in game" links still run), sends an Angular
  `ShowMod` event that no longer opens anything. `core_repository` is only loaded while its menu is open;
  `extensions.<name>` loads a module on demand. The repository's id is `modID` in `mods/db.json` (e.g.
  `MP1FNK6XS`), not the forum's `modData.resource_id`.
- (2026-12-08, #84) A `<select>` in a UI app doesn't open its dropdown (the game's UI draws off-screen and native
  popups never show): use a list of clickable rows instead.
- (2026-12-07, #59) Far terrain is drawn coarser than it is: lights 0.6-3 m above BeamNG.Earth's ground height,
  off the runway pavement, were hidden behind it from ~700 m on (KDEN 16R from 1.2 km; 13 m above showed them). No
  call reads the drawn height: `be:getSurfaceHeightBelow(pos)` gives the collision height, equal to
  `beamngEarth_api.groundHeight`; `castRayStatic(pos, dir, dist)` returned no hit there. Runway pavement isn't
  affected. The cause is the terrain's level of detail: `bngEarthTerrain`'s `screenError` is 16 px, so the drawn
  ground can be off by up to ~1.5 % of the distance; at 4 px frame times didn't change measurably at KDEN (GPU time
  can't be read). Approach lights on their light plane (lights.lua `lightPlane`) stay clear. Also: right after the camera
  jumps somewhere, `groundHeight` can answer from coarse data (heights 3.5 m off from a later build) or nil.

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

## BeamNG.drive: what a vehicle tells you about flight

- (2026-12-07, #79) A vehicle being respawned or reloaded (Ctrl+R, `core_vehicle_manager.reloadVehicle`) reads a
  huge velocity from the GE object (`veh:getVelocity()`) for a frame: about 36 km/s once, with the plane parked. A
  physics reset (`obj:requestReset`) didn't do it. Anything derived from GE velocity (our `world` source's gs) needs a
  plausibility check or a short hold after `onVehicleSpawned`.
- (2026-12-07, #59) Replacing an extension's `onUpdate` at runtime (`ext.onUpdate = f`) had no effect: the game keeps
  the hook functions it found at load. To sample something every frame from a test, wrap a function that our own
  code looks up each frame instead (e.g. `package.loaded['beamngFlight/lights'].update`, called by the core).
  Frame metrics per phase: `Engine.Debug.getLastPerformanceMetrics(t)` (`FPSLimiter` = idle under the cap,
  `Render`), `VariableRegistry.get('$fps::waitForGPU', -1)`; average over a few seconds, one call is noise.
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
- (2026-12-10, #4) `input.lua` writes `electrics.values.<name>_input` (the raw input, e.g. `rudder_input`) every
  frame, but only for inputs in `input.state`, and a vehicle starts with just steering, throttle, brake, parkingbrake
  and clutch there: a plane's `rudder` / `aileron` / `elevator` get a state at their first `input.event`. Until the
  pilot touches the rudder, nothing writes `rudder_input`, so a value added to it each frame piles up instead of being
  replaced (our yaw damper ran away this way on the Strato). Code adding onto such an electric has to check whether
  it was rewritten (ap.lua keeps the value it wrote). A plane whose hydros read `rudder_input` (the Strato) also
  ignores airplaneSurfaces' rudder trim.
- (2026-12-10, #4) Body yaw rate in the vehicle VM: the forward vector's change along the right vector
  (`obj:getDirectionVector()`, right = forward × up), per second; positive = nose swinging right. The probe sends it as
  `yawRate`.

## Plane mods

Notes on one plane mod live next to its profile: `lua/ge/extensions/beamngFlight/planes/<model>.md` (not shipped).

- (2026-12-04) The planes' flight model is plain jbeam: lift / drag triangles (`liftCoef`, `stallAngle`, `dragCoef`)
  and hydros moving the control surfaces. No Lua flight model.
- (2026-12-05) Not every plane mod uses `airplaneSurfaces`. Seen: the Mirage loads it but its bindings write
  `electrics.elevator / aileron` directly; the Avro Arrow has its own main controller (`dm_aircraft`) that drives
  `electrics.aileron / elevator` with "gradual" key modes and axis flags; the Spitfire has no flight controller, its
  bindings set `electrics.pitch / roll / yaw` and the hydros read those. So: detect planes by `airplaneSurfaces` *or*
  a profile of ours, and map our standard roll / pitch commands per plane (profile `controls`).
- (2026-12-04) Control sign conventions differ between plane mods: the Strato (vehicle `aerobatic`) binds
  "elevator up" to `input.event('elevator', -VALUE)`, the CL-215 binds "pitch up" to `+VALUE`. Anything that drives
  the controls (autopilot) needs a per-plane sign, or must find it out.
- (2026-12-10, 737-100, #115) The air thins with height: `obj:getAirDensity()` read 0.806-0.823 at about 11,000 ft
  (sea level 1.225). The stock `combustionEngine` scales its torque by `obj:getRelativeAirDensity()` each update
  (`device.intakeAirDensityCoef`, `lua/vehicle/powertrain/combustionEngine.lua` ~616 and ~746). So a plane whose
  thrust comes from a dummy combustion engine's rpm loses thrust with height on top of anything its own script does.
  The 737 at full throttle there ran 3,835 of its 7,800 rpm (coef 0.66).
- (2026-12-10) The game's air comes from the world z and the map's sea-level temperature only, and nothing sets
  the density itself (it is not a standard atmosphere: next lines, and docs/game-air.md). The vehicle VM has only
  getters: `getAirDensity`, `getAirDensityAtSeaLevel` (1.225), `getRelativeAirDensity`, `getEnvPressure`,
  `getEnvTemperature`, `getDensityAtNode`. LevelInfo has `gravity` and `temperatureCurveC` but no density field, and
  `core_environment` sets temperature, gravity, wind, fog and clouds only. BeamNG.Earth writes the real sea-level
  temperature (`temperatureCurveC`, flat) and real gravity, and world z is height above sea level. So the only
  levers are the temperature (the whole map) or a per-vehicle override like the 737's.
- (2026-12-10, #115) `obj:applyForce(node1, node2, F)` (vehicle VM) pushes with F newtons for one physics step only
  (the physics runs at 2000 Hz, `physicsDt` 0.0005 s): measured on the 737-100 (37,974 kg), 40,000 applied every
  step gave 38,600 N of push. The game's `thrusters.lua` calls it every step. A vehicle controller's
  `updateFixedStep` runs only at 100 Hz (`controller.lua`, `fixedStepTime = 1 / 100`), so a force applied from there
  averages F / 20, in short spikes of the full F: what the 737's `2,159,500` thrust really means (about 108 kN per
  engine). A steady force belongs in a physics-rate hook (a controller's `update`, which `controller.lua` runs every physics
  step, or an extension's `onPhysicsStep`). Hooking the physics step from outside: `thrusters`, `hydros`, `beamstate` and `powertrain`
  swap their own `M.update` to `nop` and back, so a wrapper around one can vanish; `powertrain.update` stays put
  while the vehicle has a running powertrain.
- (2026-12-10, #120) Fuel has weight only if its tank names nodes for it: a `fuelTank`'s jbeam `"fuel": {"[engineGroup]:": ["<group>"]}`
  lists the node groups that carry the fuel's mass (`lua/vehicle/energyStorage/fuelTank.lua`, `fuelNodes`). With no
  node in that group the tank still drains, but `fuelNodeMassCoef` is 0 and the vehicle's mass never changes. Check
  in the vehicle: `energyStorage.getStorages()[name].fuelNodes`.
- (2026-12-10, #115) Triangle aero in jbeam: a `{"dragCoef": X}` (or `liftCoef`, `stallAngle`) line inside a
  `triangles` list sets that value for every triangle after it, up to the next such line, so a plane's drag is a
  handful of lines, not one per triangle. In the vehicle VM `v.data.triangles` lists each triangle with its
  `id1..3`, `dragCoef`, `liftCoef`, `skinDragCoef` and `partName`, so its frontal area by block can be summed from
  `obj:getNodePosition` (the cross product of two edges, dotted with `obj:getDirectionVector()`). On the 737-100,
  Σ(frontal area × dragCoef / 100) × ½ρv² came out about twice the measured drag, so the game's formula is not that
  plain one (an angle weighting, or a factor); use it for shares between blocks, not absolute drag.
- (2026-12-10, #120) Airframe values in the vehicle VM: `sensors.gx / gy / gz` (acceleration, m/s², the vehicle's
  axes, gravity included: gz about −9.8 parked; `gx2..gz2` smoothed), `obj:getPitchAngularVelocity()` /
  `getRollAngularVelocity()` / `getYawAngularVelocity()` (rad/s) and `beamstate.damage` (J of energy absorbed by the
  structure, from `obj:getDissipatedEnergy()`; it jumps when something bends or breaks).
- (2026-12-10) Far from the map's origin the physics shakes: in the sandbox (no BeamNG.Earth rebase) the 737-100 at
  about 130 km out (y −130,255 m) shook violently, visually and in its structure (floating-point precision). Fly
  long tests back and forth over a plain map, or over BeamNG.Earth, which moves the origin along with the plane.
- (2026-12-10, #115, #126) The game's air, measured (docs/game-air.md, data in docs/game-air/): density is 1.225
  at sea level whatever the temperature and halves every 18.075 m per kelvin of sea-level temperature (5,208 m at
  15 °C), pressure 101,325 Pa halving every 20.629 m/K (5,944 m), both as straight lines between the halvings (the
  shape of a fast exp approximation); temperature T₀ − 6.5 K/km with no tropopause (clamped at 2.73 K, ~44 km up).
  It matches every reading to 0.01% (100 m to 22 km on Small Grid; spot checks on Utah and BeamNG.Earth). So it is thinner than the ISA up
  high (4% at 10,000 ft, 14% at 20,000, 21% at 35,000 ft: the game's 35,000 ft is the ISA's 40,000), its three values
  don't fit one gas (p / ρT runs from 287 at sea level to 467 at 35,000 ft), and a hot or cold day doesn't change sea-level density. The
  aero uses this density exactly (a sideways wind at equal ½ρv² gave a rigid box the same push within 0.15% at 1,000, 5,000 and 9,781 m;
  with the ISA's density it would differ by 23%). The same for any vehicle (737, stock pickup, a prop box), and one value per vehicle: `getDensityAtNode` is the same at nodes
  29 m apart. Gravity doesn't change it, and `getAltitude()` is the world z, not height above ground. Worked out
  in the closed engine library (`libbeamng`). `python3 dev/airsweep.py --check` tells whether a BeamNG update
  changed it. Reported to BeamNG 2026-12-10 (#126): https://www.beamng.com/threads/air-density-falls-off-too-fast-with-height-and-doesnt-match-pressure-temperature-0-40-6.113078/
- (2026-12-10, #124) No mod can set the air. The vehicle VM's environment calls are getters (`getAirDensity`,
  `getAirDensityAtSeaLevel`, `getRelativeAirDensity`, `getDensityAtNode`, `getEnvPressure`, `getEnvTemperature`,
  `getAltitude`, `getWind`, `getFlow`); the only setters are `setWind` and `setGravity` (from `strings` on
  `libbeamng`). The map's sea-level temperature (`temperatureCurveC`) moves the density too, but for the whole world
  and with wrong temperatures, and BeamNG.Earth writes it. Nobody has written about the thin air online (searched
  2026-12-10): BeamNG's forum assumes the density is accurate, and the only developer comment is that it cuts engine
  power. Height is the world z, so a map's z = 0 is sea level. To give the wings real air, scale the triangles
  (next line).
- (2026-12-10, #124) Triangle aero can be rewritten after spawn. The game creates every triangle from Lua
  (`lua/vehicle/jbeam/stage2.lua` ~551): `obj:setTriangle(-1, id1, id2, id3, dragCoef * 0.01, liftCoef * 0.01,
  skinDragCoef * 0.01, stallAngle (default 0.58), pressure, pressureGroup, externalCollision, triangleType,
  groundModel)` and keeps the returned id as `triangle.cid` in `v.data.triangles`. Calling it again with that cid
  does NOT update the triangle (tested on the 737-100 in flight, 2026-12-10): it returns the cid it was given but adds
  a triangle (`obj:getTriangleCount()` 1,696 → 3,395 after one pass over all of them), and the original keeps its
  coefficients: drag × 0 on every triangle left the acceleration unchanged (0.01 vs 0.03 m/s², where all the drag
  gone would be about 0.8). The added copies did little that showed (same speed, a slight climb at about 1.1 g); a
  vehicle reset clears them. No other per-triangle setter exists (`strings` on `libbeamng`: `setTriangle`,
  `breakCollisionTriangle`, `isTriangleBroken`, `getTriangleCount`, `getCollidableTriangleCount`). Untested ways
  left: break the original (`breakCollisionTriangle`) and add a scaled copy, if a broken triangle stops making
  aero forces and an added one makes them; or rewrite `v.data.triangles` before the physics is built (stage2 reads
  `dragCoef` from it at spawn), via the jbeam loading, at spawn only.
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
- (2026-12-10) Testing a change to a plane mod: an unpacked copy in `mods/unpacked/<name>/` (the zip moved out of
  `mods/`) is picked up without a game restart after `core_modmanager.initDB()` plus Ctrl+R on the vehicle. To check
  which version of a controller is running, read its file's upvalues in the vehicle VM:
  `debug.getupvalue(controller.getController('<name>').updateFixedStep, i)`. Mark every change `LOCAL TWEAK` with the
  original line kept.

## BeamNG.Earth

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
- (2026-12-06) `beamng.log` can lose lines from the middle of a long session: after ~1.6 h of flying, the lines from
  about 2500 s to 5500 s of game time were gone while the game kept appending to the same file (earlier and later
  lines intact; cause unknown). Read the log right after a test rather than at the end of the session.
  Cause found (2026-12-06): the game keeps at most 15000 lines; on reaching that it writes `The maximum of 15000 logs
  was reached. The last 25% beyond this point got cut` and drops a block of older lines. Our autopilot's trace (twice a
  second, now behind a Mod Dev Tools switch) and BeamNG.Earth's `Failed to create resource ... TOWN*.DDS` errors filled
  it. A tool tailing the log sees the file shrink.
- (2026-12-06) BeamNG.Earth's Real sky (its default) keeps the level's TimeOfDay on the real clock: `play` on,
  `dayLength` 86400, re-synced to real UTC every 30 s (`beamngEarth_sky.sync`). The game's clock stops while paused
  and runs slow in slow motion, then jumps to real time at the next re-sync (+11.5 s after a 10 s pause). Time spans
  of the flight must come from `dtSim`, never from differences of `getTimeOfDay()`. In its Manual sky the clock is
  the game's alone. (#57)
- (2026-12-06) Drawing many points of light (airport lights test, `dev/.../beamngFlightDev/lighttest.lua`):
  - `debugDrawer:drawDot(pos, sizePx, color)`: fixed pixel size at a world position, hidden behind terrain and
    buildings, but not dimmed by fog or cloud, no bloom. One Lua call per dot per frame (~0.5 µs each); no batched
    form. ~2000 dots a frame cost ~1 ms Lua and some FPS; ~10000 froze the game (a 7.8 s frame). BeamNG.Earth draws
    its aircraft lights with `drawSphere` scaled to a pixel size.
  - `ProceduralMesh` (runtime mesh, `createMesh({ parts })`, no files): one object per set of lights, no per-frame
    cost, fogged and hidden like any world object. It has no shadow switch and ignored the material's `castShadows`:
    a translucent material casts none. Front face: winding normal away from the viewer, shading normal toward it
    (the game's `editor/toolUtilities/meshPart.lua`). Past 65535 corners in one mesh the game hangs (same file).
  - Glowing material: PBR (version 1.5) `emissiveFactor` + `emissiveIntensityNits`, translucent, blend `Add`. At night
    the exposure makes ~1500+ nits clip to white (green turned white); 150 nits keeps the colour but doesn't bloom.
    A PBR material's `baseColorMap` / `emissiveMap` were ignored (a flat square). For a soft coloured glow use the
    older material kind the game's coronas use: `emissive` on, `diffuseMap` `/core/art/special/corona.color.dds`,
    `diffuseColor` the tint, translucent, blend `AddAlpha` (the texture's alpha is the falloff).
  - Billboards work: a Collada `.dae` whose node is named `BB::<name>` (Torque's billboard prefix) always faces the
    camera, placed as a TSStatic (`shapeName` the .dae path, mod root relative). Its quad can show the camera its back:
    the material must be double-sided or it's culled (green / red halos vanished while the two-sided white showed).
    Halos as billboards stay round from every side, where the mesh's flat quads went edge-on to slivers.
  - Scale (billboard halos, translucent additive, as TSStatics or Forest items): 500-10000 held the 60 fps cap while
    mostly off screen; our per-frame side check cost ~0.05 ms at 10000. Making them: TSStatics ~175 ms for 10000 (one
    hitch), Forest ~27 ms for 5000. A ramp of Forest halos (1000 a second, 20 m apart) reached 54000 at the 60 fps cap
    (render CPU ~1.5-2 ms, 6-7 ms idle left).
  - Deleting thousands of our shape objects at once crashed the game twice (2026-12-06, identical SIGSEGV stack in
    the main thread, seconds after): 10000 TSStatics via `deleteAllObjects`, and `delete()` of a Forest holding 55000
    items (the camera moving at the time). The engine seems to use the freed objects a frame later.
    `crash-reports/`. Removing a Forest's items in batches (`forestData:removeItem(item)`, 300 a frame) went fine,
    but `delete()` of the then empty Forest crashed the game a second or two later as the camera moved (a third
    crash, through a Lua call). Never delete a Forest: empty it and reuse it, as BeamNG.Earth does (`trees.lua`: a
    pool of emptied Forests; "deleting a Forest whose items are in the physics' static collision hung the game").
    Keep each item handle `createNewItem` returns, to remove it.
  - Scale, a 47 x 47 x 47 cube of Forest halos 2 m apart (all near and in view, KDEN): 100000 reached, added 1000 a
    second; average frame 16.7 -> ~17.6 ms, render CPU flat ~1.5 ms, ~5 ms idle left throughout.
  - A Forest ignores `hidden` for drawing: `forest.hidden = true` sets the flag (`isHidden()` true, ~13 µs) but its
    items stay drawn (probe 2026-12-06, `lighttest.hideProbe`). Reading `forest.hidden` back gives nil when false.
    Items that must switch on and off: TSStatics (their `hidden` works), or remove / add the items.
  - Detail levels keep far lights visible with no Lua (tested 2026-12-06, `tools/halo_dae.py`): a `.dae` with
    `base00 > start01 > BB::halo_a<N>` nodes, one quad per level, each twice the last, the engine drawing level `_a<N>`
    while the shape's radius covers at least N pixels. Billboarding works on every level. 7 levels (1x to 64x) kept
    halos at a few pixels from 1 km to 25 km, where the one-level halo was gone past ~500 m. `TSStatic.forceDetail`
    exists (-1 = automatic). `ShapePreview():setObjectModel(path)` then `:getTSShapeInfo().details` lists a shape's
    levels (name, size) without placing it.
  - Halo brightness (the corona material's `diffuseColor` times a factor, night, 200 m, tested 2026-12-06,
    `lighttest.brightRow`): colours above 1 are taken, but at night 0.25x already clipped the centre to white; the
    factor then only widens the glow. Peaks (0-255) for 0.005 / 0.01 / 0.02 / 0.04 / 0.08 / 0.16 / 0.32: white 48 / 75 /
    114 / 151 / 207 / 244 / clipped; green kept its colour to 0.16 and turned whitish at 0.32. A warm white tint
    (1 0.85 0.6) came out nearly neutral.
  - Halo brightness by light and distance (2026-12-06, no clouds; green, 200 m unless said): night ~0.02-0.16x;
    dusk (time 0.33) 1x showed green, 4-16x went white, 64x+ a larger green-edged glow; day (0.1) needed 16x+ and
    was still faint (+20-35 over the ground), as real lights are by day. The same 0.08x was invisible at dusk and by
    day. At night, distance (no dimming, 0.5 / 1 / 2 / 4 / 8 / 16 / 25 km): 153 / 162 / 116 / 122 / 79 / 87 / 42 (fog
    and haze halve it by ~8 km). The game's auto exposure can't be read (`PostEffectLocalExposureObject` holds only
    its settings), so brightness has to follow the sun. TimeOfDay `time`: 0 noon, 0.5 midnight; `getLightState()`
    gives `nightStart` / `nightEnd` (0.354 / 0.729 at KDEN in June) and `isNight`.
  - The sun's elevation (degrees): the ScatterSky `sunsky`'s `elevation` field, e.g. +5.2 at TimeOfDay 0.33, -4.4 at
    0.37, -25 at midnight (KDEN, June); the game's street lamps (`getLightState().nightLightsActive`) came on between
    0.35 and 0.37 (sun ~0 to -4 deg).
  - Halo size far out (2026-12-06, #58): the detail levels do set it (a 20 px floor next to a 5 px one at 4 km was
    clearly larger), but the visible dot is only the corona texture's bright centre, a fraction of the quad, blurred
    by the game's post-processing: 5 vs 8 px floors looked the same. The PAPI uses 10 px. Swapping `shapeName` on a
    live TSStatic seemed not to reload its shape; a new object does. A live `scale` change shows at once.
  - A colour per object on a shared material (2026-12-06, PAPI test, #58): the material's `instanceDiffuse` on, then
    each TSStatic's `instanceColor` multiplies its colour, brightness included (values below 1 dim it). Works with
    the corona-style halo material. A change after placing shows only after `obj:updateInstanceRenderData()` (~1 µs;
    the game's night lights in core/environment.lua do the same); the field alone changed nothing on screen.
  - A large time-of-day jump (`core_environment.setTimeOfDay({ time = 0.33 })` from 0.1, our lights loaded) crashed
    the game once (2026-12-06, SIGSEGV through BeamNG.Earth's `libbngearth_gcpatch.so`, crash-reports/); the jump
    before it was fine. Stepping the time (0.002-0.005 every 0.5 s) from +30 deg sun to -1.4 deg and back went fine.
    Step it in tests until the cause is known. Steps of 0.003 every 0.4 s from 0.218 to noon and 0.012 back
    (dark: 4x is fine) went fine too (2026-12-07, #59). With BeamNG.Earth's sky on Manual
    (`beamngEarth_sky.getMode()`) the time stays where it's set; on Real it goes back to real time within 30 s.
  - Screenshots from Lua: `require('screenshot').createScreenshotTracked({ filename = rel, writeJPG = true })` writes
    under the user folder a few frames later; the folder names come out lower-cased. The free camera:
    `commands.setFreeCamera()`, `core_camera.setPosition(0, pos)`, `core_camera.setFreeCameraYawPitchRollDeg(yaw,
    pitchDown, 0)` (dev helpers: `beamngFlightDev_remote.cam` / `camAt` / `shot`).
  - CPU time per engine phase (Render, Lua, FPSLimiter = idle under the cap, ...): `Engine.Debug.getLastPerformanceMetrics(t)`
    fills the table it is given (returns nothing); `VariableRegistry.get('$fps::cpuTime' / '$fps::waitForGPU', -1)`;
    `Engine.getCurrentFpsLimitReason()` (vsync, foreground / background caps, focus). `$fps::gpuTime` read -1 (off).
    BeamNG.Earth's `frameprofile.lua` reads the same.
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
- (2026-12-09, #111) Engine calls from GE Lua, measured while moving work onto our frame scheduler: making a TSStatic
  (createObject, shape, register, position) ~0.4 ms each, even from a pool of hidden ones; a material's
  `flush()` + `reload()` ~0.15 ms; a Forest item ~5 us. Showing a few hundred hidden TSStatics at once took ~11 ms in
  one frame. Parsing in small slices still gives one ~15 ms slice now and then at a different place each run, with
  more of them when big tables grow as they fill (sizing them up front with LuaJIT's `table.new` left fewer): the
  heap's work, not ours.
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
