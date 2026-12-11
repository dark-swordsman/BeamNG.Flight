# Quirks: BeamNG.drive: flight values and physics

What the vehicle reports (airspeed, attitude, rates, g), the game's air (density, pressure, temperature), triangle aero, forces, fuel weight, far-from-origin shaking.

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
- (2026-12-10, #4) Body yaw rate in the vehicle VM: the forward vector's change along the right vector
  (`obj:getDirectionVector()`, right = forward × up), per second; positive = nose swinging right. The probe sends it as
  `yawRate`.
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
