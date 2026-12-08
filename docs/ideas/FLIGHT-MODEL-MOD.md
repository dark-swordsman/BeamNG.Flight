# BeamNG Flight Model Mod: Concept Notes

> **Status: just an idea (2026-12-07).** Nothing here is planned or being built. BeamNG.Flight leaves the flight
> model to BeamNG and the plane mod's jbeam aero (AGENTS.md), and that stays the rule unless this idea is taken up.
> A proper flight model would likely need software running outside the game, or deep hooks into the game's
> binaries, which would break the mod's Lua-and-UI-only nature. That could change if the mod ends up running
> external software for other reasons anyway (e.g. a module for BeamNG.Earth's server, or a server of our own).
> Tracked in #83.

## Goal
Replace BeamNG.drive's built-in per-triangle aerodynamics on aircraft mods with a proper flight model that has interacting surfaces, while keeping BeamNG's soft-body strengths: wing flex, structural damage, gear and ground contact, and crashes.

## Why the stock model falls short
- Stock aero reuses the vehicle's collision triangles. Each one is simulated independently at about 2 kHz, with an optional airfoil curve per triangle.
- Because the triangles act independently, there is no interaction between surfaces:
  - no wing downwash onto the tail
  - no spanwise flow or lift distribution, so induced drag is only roughly right and stalls don't progress realistically from root to tip
  - no explicit ground effect, so there is no cushion or float in the flare
  - no prop-wash over the tail
- The atmosphere model is minimal: density barely changes with altitude.
- It's hard for modders to calibrate, so flight quality varies wildly between mods.
- **Strengths to keep:** aero follows the deformed geometry, and ground handling, gear and crash behaviour are best-in-class.

## Rough comparison (author's judgment, out of 10)

| Category | BeamNG (good mod) | FS2004 | FSX | MSFS 2020 | X-Plane 12 | DCS (full-fidelity module) |
|---|---|---|---|---|---|---|
| Takeoff | 6 | 4 | 5 | 7 | 8 | 9 |
| Cruise | 4 | 6 | 7 | 8 | 8 | 8 |
| Maneuvers | 5 | 3 | 4 | 6 | 8 | 9 |
| Stalls / spins | 4 | 2 | 3 | 6 | 7 | 9 |
| Landing (flare) | 4 | 3 | 4 | 6 | 8 | 8 |
| Touchdown / ground handling | 9 | 2 | 3 | 5 | 7 | 8 |
| Crashes / structural failure | 10 | 1 | 1 | 2 | 3 | 6 |

## Approach (mod-side, no engine changes)
1. **Disable stock aero** on the aircraft's lifting surfaces by setting their triangle lift and drag coefficients to zero.
2. **Run a custom vehicle Lua controller** that, every physics step:
   - reads wing and tail node positions and velocities, including the deformed shape, so flex comes for free
   - computes aero forces with the custom model
   - applies the forces back onto the nodes
3. **Describe the aircraft in data on the JBeam side:** which nodes form each wing section, airfoil per section, control-surface hinge axes and deflection limits. This makes the controller reusable across aircraft.

> Check before building: the exact current API names for applying node forces, reading node state, getting height above ground, and the vehicle Lua update rate. Assume pure Lua (LuaJIT) with no native code or FFI.

## Fidelity tiers

### Tier 1: Strip theory plus corrections (weekend to a few weeks)
- Split each wing into spanwise strips, each with a real airfoil curve (CL, CD and CM vs. angle of attack, including post-stall).
- Add the interactions by hand:
  - induced drag from aspect ratio and Oswald efficiency
  - tail downwash, derived from the wing's lift with a time lag
  - ground effect, scaled by height divided by wingspan
  - prop-wash velocity over the tail and inner wing
  - an International Standard Atmosphere (ISA) density curve by altitude
- Expected result: fixes most cruise and flare problems, and should beat FSX across the board.

### Tier 2: Vortex lattice method (VLM) (weeks to a couple of months)
- A panel model where all surfaces induce flow on each other: downwash, lift distribution and stall progression come out on their own.
- About 50–150 panels, solved as a small linear system.
- Solve at 100–200 Hz rather than 2 kHz, and interpolate or hold forces between solves. Aero changes slowly compared with the structure.
- Expected result: approaches X-Plane-style flight on top of BeamNG deformation.

### Tier 3: Real-time CFD
- Not feasible.

## Main risks
- **Numerical stability:** large, fast-changing forces on a stiff soft body at 2 kHz can make the airframe vibrate apart. Expect to spend significant effort on force smoothing, damping and rate limiting. This is likely the real bottleneck, not the aero maths.
- **Validation:** needs real reference data per aircraft (lift curves, stall speeds, roll rates, glide ratio). Without it, the result is only plausible, not accurate.
- **Performance:** a LuaJIT budget shared with the rest of the frame, multiplied by every aircraft in the scene.
- **Authoring cost:** setting up per-aircraft data must be simple, or other modders won't use it.

## Open questions
- Which test aircraft has good public reference data to validate against?
- Should Tier 1 be designed so Tier 2 can replace the force solver without changing the aircraft data format?
- How should damaged or missing surfaces be handled: drop panels, or rebuild the lattice?
- Which instruments are needed to debug it (airspeed, angle of attack, sideslip, per-strip lift overlay)?