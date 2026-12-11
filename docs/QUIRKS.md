# Quirks and findings

Non-obvious facts about BeamNG.drive, its Lua/UI, plane mods and BeamNG.Earth, one file per topic in `quirks/`.
Read the ones for the area you touch. Add a dated line (`- (YYYY-MM-DD, #issue) …`) to the file for its topic; a
new topic, or one past ~150 lines, gets its own file, listed here. *(darks-tweaks)* entries were learned in that mod.
One plane mod's quirks go in its `planes/<model>.md`, not here.

- [game-lua.md](quirks/game-lua.md): extensions and reloading, the file system (lowercase names), the log, the
  clock, spawning and placing vehicles, LuaSocket, engine-call costs.
- [game-ui.md](quirks/game-ui.md): the UI browser (what it can't reach), UI apps (Vue, frames, clicks, inputs),
  Lua ↔ UI calls, audio and speech, menus, game messages.
- [game-drawing.md](quirks/game-drawing.md): debugDrawer, ProceduralMesh, ImGui windows, far terrain drawn coarse.
- [flight-physics.md](quirks/flight-physics.md): what the vehicle reports (airspeed is ground speed, attitude, g),
  the game's air (not ISA, no setter), triangle aero, applyForce, fuel weight, shaking far from the origin.
- [plane-mods.md](quirks/plane-mods.md): how plane mods are built and controlled (jbeam aero, airplaneSurfaces,
  control signs, raw input electrics), testing a change to one.
- [beamng-earth.md](quirks/beamng-earth.md): launcher and add-ons, the API, ground heights, map tiles, the world
  frame (rebase, z is not altitude), weather and wind, traffic, airport data, folders, CPU and profiler.
