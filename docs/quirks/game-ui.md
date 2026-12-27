# Quirks: BeamNG.drive: the UI

The CEF browser (what it can and can't reach), UI apps (Vue, frames, clicks, inputs), Lua ↔ UI calls, audio and speech, menus, game messages.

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
- (2026-12-04) The UI's browser can't reach outside URLs, localhost included: a `fetch` to `http://127.0.0.1:…`
  is cancelled (`beamng.log`: `E|OnBeforeResourceLoad| Resource cancel URL=…`). GE Lua has LuaSocket
  (`require('socket')`), so a local UDP or TCP listener in GE works (our dev remote does that). The game's own
  external UI server (`ui_extApp`, setting `externalUI2`) would also take Lua from outside, but listens on all
  addresses (port 8084): not for development use.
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
- (2026-12-08, #61) Web Audio from the UI is heard in game (tested by ear, native Linux, BeamNG.drive 0.40.6, BeamNG.Earth 1.11.3): it's its own OS audio
  stream ("Chromium", from BeamNG.drive.x64), beside the game's FMOD stream ("FMOD Audio"). It ignores the game's
  master volume and keeps playing while the game is paused. Lua can read the volume settings
  (`settings.getValue('AudioMasterVol')`, `'AudioIntercomVol'`, ...) to follow them by hand.
- (2026-12-09, #97) The UI's Web Audio decodes an Ogg Opus file from our mod: `fetch('/ui/modules/apps/<App>/x.ogg')`
  (a VFS path from the root) then `decodeAudioData` (a 15 KB, 9.5 s clip, 16 kHz mono). A new `AudioContext` starts
  `running` with no click needed. An app's module is evaluated again when the app remounts (its files edited), so an
  `AudioContext` it made keeps playing under the new one unless it's closed: keep it on `window` and close the old
  one first (radio/radio.js).
- (2026-12-27, #99) Correction: an `AudioContext` starts `running` only once the page has had a real click or key press
  (Chromium's autoplay rule; the log says "The AudioContext was not allowed to start"). The main menu's clicks count,
  so players rarely meet it; a game launched straight into a level does. Scripted `.click()`s don't count.
- (2026-12-15, #147) The UI page has WebCodecs with Opus (BeamNG.drive 0.41.0, its CEF on Chromium 150; the page is
  a secure context, origin `local://local`): `AudioDecoder.isConfigSupported` says yes for mono Opus at 8, 16 and
  48 kHz, `AudioEncoder` at 48 kHz; 200 ms of a tone encoded to 11 packets and decoded back whole. So Opus voice can
  be decoded in the UI, packet by packet, with no WebAssembly (which it lacks). `MediaRecorder` takes
  `audio/webm;codecs=opus` too. Probe: JS run with `be:executeJS`, its result handed back with `bngApi.engineLua`.
- (2026-12-08, #48; still so on 0.41.0, 2026-12-15) The UI's browser can't open a microphone (BeamNG.drive 0.40.6, BeamNG.Earth 1.11.3): `navigator.mediaDevices` lists the audio inputs, but
  `getUserMedia({audio: true})` is refused (`NotAllowedError: Permission denied`). A WebSocket to 127.0.0.1 never
  opens either (no event, no cancel line in the log), like `fetch` (2026-12-04). So voice in or out of the game goes
  through a program beside it, talking to GE Lua over LuaSocket on 127.0.0.1.
- (2026-12-08, #61) The game's mixer (BeamNG.drive 0.40.6) has an Intercom channel (`AudioIntercomVol`, its own slider in the audio
  options, default 0.8; `core/settings/audio.lua`) made for the rally co-driver's pacenotes:
  `Engine.Audio.intercomPlayPacenote({filename = ...})` plays a sound file on it and returns a channel id,
  `Engine.Audio.intercomStopPacenote(id)` stops it (`gameplay/rally/audioManager.lua`). Whole files only.
- (2026-12-04, #27) Mod UI code runs without any UI app on screen: `ui/ui-vue/mods/<mod>/index.js` exporting
  `onLoad` / `onUnload` is an entry point (`<game>/ui/ui-vue/mods/README.md`; found by
  `lua/ge/extensions/ui/uiMods.lua`, rescanned on `UiModsChanged`). It can call GE Lua with
  `window.bngApi.engineLua(str)`. But the UI page (`local://local/ui/entrypoints/main/index.html`, where every app
  lives too) has the Content Security Policy `worker-src 'none'`: every Web Worker (file, `blob:`, `data:`) is
  blocked ("violates the following Content Security Policy directive"; the error event has no message). And
  `WebAssembly` is not defined there. Both are set by the game, not the HTML. No `SharedArrayBuffer`. So UI JS is
  one thread, shared with every app. `fetch` of a mod file works but is slow: 8.8 MB took 2.6 s (Lua `readFile` 7 ms);
  JS parsed it in 81 ms.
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
- (2026-12-27, #172) The game's own `inputHints` app is interactive and 450 x 600 px in the top right corner: stacked
  after ours in our fresh layout, it blocked 7 of the MFD's 9 tabs while looking empty. Our app now always sits above
  (`z-index` 2 on its `.overlay-item`, app.vue `cover`); before, only in edit mode.
