# Strato HMX 920 (vehicle `aerobatic`): quirks

Read-only reference: the mod's zip in `<user folder>/mods/repo/`. Profile: `aerobatic.lua`.

- (2026-12-04) Main controller `vehicles/aerobatic/lua/controller/aerobatic.lua`.
  Electrics it publishes: `cust_airspeed` (needle angle, not knots), `heading` (`-obj:getDirection()` in degrees: the
  world frame, not true north), `accz` (g), `stall_warning` (0..1), `warning_light`, `fuel` / `fuelVolume`,
  `aero_power` / `battery_voltage` (its electrical bus), `throttle` (0..1; throttle is
  `electrics.values.throttle`, nudged by `throttle_change`), `rpm`. Overspeed warning at 220 kt IAS. The zip also has
  a stale `vehicles/aerobatic/aerobatic.lua` copy that jbeam doesn't load.
- (2026-12-10, #4) Rudder: its rudder hydros (`aerobatic_rudder.jbeam`) read `rudder_input`, the game's copy of the
  raw rudder input (docs/QUIRKS.md), not airplaneSurfaces' `rudder`, so its rudder trim does nothing (#132). "Rudder
  Right" sends `+VALUE` and swings the nose right (checked in flight: +0.1 at 133 kt gave +2.7 deg/s of yaw and 0.9 deg
  more sideslip to the left).
- (2026-12-10, #4) In straight flight it holds about 0.8 deg of sideslip (air from the left; propeller yaw, likely)
  that needs about -0.1 rudder to remove; the yaw damper's sideslip term takes only a little of it (#132). Flight
  notes: `aerobatic/2026-12-10-flight-1.md`.
- (2026-12-10) Configs: the default `aerobatic_aerobatics_dark.pc` wouldn't trim out under the autopilot (11 deg bank,
  8 deg slip; #134); tests use `aerobatic_race.pc`.
