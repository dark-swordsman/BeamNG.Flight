# Flight model: what we change in how planes fly, and why

Every change BeamNG.Flight makes, or tests, to how a plane flies (thrust, drag, lift, the atmosphere it sees), with
the reasoning, the data behind it and the numbers it was checked against. Read this before touching any of it; add
to the decision log below in the same commit as the change.

Status (2026-12-10): **open question of scope.** AGENTS.md says "BeamNG's own physics flies the plane (the plane
mod's jbeam aero); this mod never writes a flight model." Everything so far lives only in dark's local, unshared copy
of one plane mod (the 737-100, `LOCAL TWEAK` comments). dark wants to go further: an induced-drag force for the 737
(#124), and maybe later a generic model for every plane, possibly as its own mod. That changes the rule above, so it
is dark's decision, to be recorded here and in AGENTS.md when made.

## How BeamNG flies a plane (what we found)

- **Lift and drag** come from the jbeam's triangles: each triangle block has `dragCoef` / `liftCoef` / `stallAngle`,
  and the game turns airflow over each triangle into force with its air density. Drag then grows with dynamic
  pressure (IAS²) and nothing else: no induced drag from making lift, no rise near Mach 0.75. Measured on the 737-100
  at 12,000, 22,000 and 32,000 ft: 29.7 kN × (IAS / 220 kt)² within a few percent (flight 3).
- **Thrust** comes from each plane's own script, usually `obj:applyForce`, which pushes for one physics step only
  (2000 Hz); called from a controller's `updateFixedStep` (100 Hz) it averages a twentieth (docs/QUIRKS.md).
- **The air**: temperature follows the standard atmosphere; density falls faster with height (19% thinner at
  32,000 ft; docs/QUIRKS.md). Nothing lets a mod change the air's density; aero forces and `getRelativeAirDensity`
  both use the game's.
- **Engines**: a stock `combustionEngine` used as a stand-in loses torque (so rpm) with density, on top of anything
  the plane's script does.

## Decision log

Newest last. Each entry: what, where it lives, why, the evidence, and what it was checked against.

1. **2026-12-10, 737-100, thrust (#115). Local copy only.** Per engine: 62.3 kN (JT8D-7 takeoff rating, FAA TCDS
   A16WE) × the plane author's rpm curve × lapse, lapse = (game relative density)^0.7 × (1 − 0.85 M + 0.45 M²), fitted
   to NASA JT8D data (docs/references/jet-engines.md). Applied every physics step. The engine's density cut is
   cancelled so the rpm (the spool-up and idle) is the throttle part and the lapse does the height part once.
   Why: the author's thrust was 108 kN per engine at sea level and fell to a quarter of that by 11,000 ft through
   three stacked cuts. Checked: 119 kN measured from a standstill (formula 125 less rolling drag); at 12,000 ft the
   lapse came out as designed. Uses the game's density, not the ISA's, so thrust and drag see the same air.
2. **2026-12-10, 737-100, drag (#115). Local copy only.** Every jbeam `dragCoef` × 0.4 (16 lines, 8 files; lift
   untouched, the balance between blocks kept, dark's choice over cutting only the control surfaces). Why: lift /
   drag was 5.6 (66 kN at 220 kt, 12,000 ft, clean), a real jet of its kind about 14. Checked: 29.7 kN at the same
   point (L/D 12.5); full throttle tops out at 316 kt (12,000 ft), 270 kt / 413 TAS (22,000 ft), 218 kt / 411 TAS,
   Mach 0.70 (32,000 ft). Known gap: a real 737-100 cruises about Mach 0.73-0.78 on less than full thrust, so the
   drag is about 1.4× too high at cruise while about right at 220 kt: one scale can't fit a drag with only the IAS²
   part. Next: #124.
3. **2026-12-10, the atmosphere: left as the game has it.** Our IAS uses the game's density, which is what the
   wings feel, so it's right for the sim; it reads about 10% lower than a real plane's at the same true airspeed at
   32,000 ft. Compare against real figures at the ISA height with the same density (game 32,000 ft ≈ ISA 36,000 ft).

## Data and tools

- Flight data per plane: `lua/ge/extensions/beamngFlight/planes/<model>/YYYY-MM-DD-flight-N.md` (737-100: flight 3).
- The flight recorder and `dev/flightlog.py` (#120): steady level points give drag = thrust directly.
- Real-world sources: docs/references/jet-engines.md.
