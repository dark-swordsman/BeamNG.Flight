# Avro Arrow (vehicle `arrow`, mod `arrow.zip`)

- (2026-12-05) No `airplaneSurfaces`. Its own controller `dm_aircraft` (`vehicles/arrow/LUA/controller/dm_aircraft.lua`)
  is the main controller: writes `electrics.aileron / elevator / rudder` each frame from `elevatorInput` etc. Modes
  per axis: Direct (value = input) or Gradual (value += input / 2 per second; the default for elevator and aileron,
  rudder Direct). Axis bindings write the electrics themselves and set `elevatorAxis` / `aileronAxis` / `rudderAxis`
  true, after which the controller leaves that axis alone. Our profile sets those flags while engaged.
- Thrust: its own, `electrics.aircraft_throttle` (0.01..0.99, +/- keys ramp it, > 0.95 afterburner), applied as node
  forces in `update()`, fading out between 15,240 and 27,432 m (world z). The engine breaks on a damaged beam or water.
- Its own electrics: `altitudeFT` (world z), `rollDeg` / `pitchDeg` / `yawDeg`, `gForceCur`, `landingGear`, `airbrake`.
- Signs from its bindings: "elevator up" `elevatorInput = +VALUE`, "bank right" `aileronInput = +VALUE`. Unverified in
  flight.
