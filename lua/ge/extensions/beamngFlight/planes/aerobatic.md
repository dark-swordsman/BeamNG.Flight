# Strato HMX-105 (vehicle `aerobatic`): quirks

Read-only reference: the mod's zip in `<user folder>/mods/repo/`. Profile: `aerobatic.lua`.

- (2026-12-04) Main controller `vehicles/aerobatic/lua/controller/aerobatic.lua`.
  Electrics it publishes: `cust_airspeed` (needle angle, not knots), `heading` (`-obj:getDirection()` in degrees: the
  world frame, not true north), `accz` (g), `stall_warning` (0..1), `warning_light`, `fuel` / `fuelVolume`,
  `aero_power` / `battery_voltage` (its electrical bus), `throttle` (0..1; throttle is
  `electrics.values.throttle`, nudged by `throttle_change`), `rpm`. Overspeed warning at 220 kt IAS. The zip also has
  a stale `vehicles/aerobatic/aerobatic.lua` copy that jbeam doesn't load.
