# Quirks: BeamNG.drive: drawing in the world and on screen

debugDrawer, ProceduralMesh, ImGui windows, far terrain drawn coarse.

- (2026-12-04) GE Lua can draw Dear ImGui windows (`ui_imgui`, `im.Begin(...)`): BeamNG.Earth's profiler
  (`lua/ge/extensions/beamngEarth/profiler.lua`) is one. They're drawn by the game's renderer, not the UI's GL-less
  browser, so they're an option for heavy displays. They stay inside the game window (dark checked: the profiler can't
  be dragged out). The bindings include multi-viewport (`GetConfigFlagsViewportsEnable`, `SetNextWindowViewport`,
  `lua/common/extensions/ui/imgui_luaintf.lua`), which would allow separate OS windows, but whether the game turns
  viewports on is unchecked.
- (2026-12-07, #59) Far terrain is drawn coarser than it is: lights 0.6-3 m above BeamNG.Earth's ground height,
  off the runway pavement, were hidden behind it from ~700 m on (KDEN 16R from 1.2 km; 13 m above showed them). No
  call reads the drawn height: `be:getSurfaceHeightBelow(pos)` gives the collision height, equal to
  `beamngEarth_api.groundHeight`; `castRayStatic(pos, dir, dist)` returned no hit there. Runway pavement isn't
  affected. The cause is the terrain's level of detail: `bngEarthTerrain`'s `screenError` is 16 px, so the drawn
  ground can be off by up to ~1.5 % of the distance; at 4 px frame times didn't change measurably at KDEN (GPU time
  can't be read). Approach lights on their light plane (lights.lua `lightPlane`) stay clear. Also: right after the camera
  jumps somewhere, `groundHeight` can answer from coarse data (heights 3.5 m off from a later build) or nil.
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
