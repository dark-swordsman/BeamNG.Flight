# Dassault Mirage 2000 (vehicle `mirage`, mod `mirage.zip`, version 2.21)

In the repository: https://www.beamng.com/resources/dassault-mirage-2000.36075/ Issue: #78 (profile). A tailless delta.

- (2026-12-27) `airplaneSurfaces` is commented out in `mirage_fus.jbeam`. The bindings set `electrics.elevator / aileron /
  rudder` directly and nothing rewrites them every frame. `vehicles/mirage/lua/mirage_lua.lua` mixes them each frame:
  `elevon_l = elevator + aileron + elev_trim`, `elevon_r = elevator - aileron + elev_trim`; the hydros read `aileron`,
  `elevator` and the elevons.
- Signs, checked in flight: elevator up is negative (`pitchSign` -1), aileron right positive (`rollSign` 1).
- Throttle: the lever is `electrics.throttlemirage` (0..1), copied to `throttle` every frame, moved by `throttleup` /
  `throttledown` at 0.25/s; a throttle axis writes `throttlemirage` directly. Its engine follows seconds later, and
  under a fifth of the lever holds 300 kt at 10,000 ft (gear as spawned), so SPD needs low gains. Full rpm at about 70-80% lever near the ground (its author).
- Pitch trim: `electrics.elev_trim` (-1..0.6), moved by its trim keys. Left alone by the autopilot, which adds to it.
- Gear: `mirage_lua.gear(VALUE)`, state in `electrics.gears` (0 out, 1 in). Reverse thrust only with the gear out and the
  lever at 20% or less.
- With the lever under 3% or the gear in it keeps the brakes at 0.1 or more.
- Rudder: `electrics.rudder`, right positive by its bindings; not tried by us, so no yaw damper.
