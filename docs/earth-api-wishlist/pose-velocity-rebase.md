# Velocities without the rebase's move

Theme: world. Kind: API. State: worked around (#117).

**Wanted:** `pose()`'s `ve`, `vn`, `vu` (and `speed`) to be the vehicle's own velocity in every frame, the frame of a
rebase included. Today they come from the game engine side's `veh:getVelocity()`, which is the frame's change of
position, so the frame a rebase moves the vehicle they hold the move: z drops by d²/2R (0.35 m at 2.2 km read as
10.6 m/s up; ~5 m at 8-15 km as 17,000-20,000 ft/min, once 1.9 million) and x / y by the whole rebase distance. Any
add-on using `pose()` for speed, climb rate or track (a speedometer, a HUD, a recorder) sees a one-frame spike at each
rebase. Holding the last frame's velocities in that frame (or taking the vehicle VM's velocity) would fix it for all.

**Meanwhile:** `sources/earth.lua` keeps the last frame's `ve` / `vn` / `vu` in a frame whose anchor changed or whose
position jumped further than the speed explains; the autopilot only starts ALTS on a vertical speed confirmed over
two frames and under 300 m/s.

**Tally:**
- 2026-12-16, #117: the vertical speed spike started the altitude capture thousands of feet early.

**Others asking:** none seen.
