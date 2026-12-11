# Quirks: Plane mods in general

How plane mods are built and controlled (jbeam aero, airplaneSurfaces, control signs, raw input electrics), testing a change to one.

Notes on one plane mod live next to its profile: `lua/ge/extensions/beamngFlight/planes/<model>.md` (not shipped).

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
- (2026-12-10) Testing a change to a plane mod: an unpacked copy in `mods/unpacked/<name>/` (the zip moved out of
  `mods/`) is picked up without a game restart after `core_modmanager.initDB()` plus Ctrl+R on the vehicle. To check
  which version of a controller is running, read its file's upvalues in the vehicle VM:
  `debug.getupvalue(controller.getController('<name>').updateFixedStep, i)`. Mark every change `LOCAL TWEAK` with the
  original line kept.
