# Flight model: what we change in how planes fly, and why

Every change BeamNG.Flight makes, or tests, to how a plane flies (thrust, drag, lift, the atmosphere it sees), with
the reasoning, the data behind it and the numbers it was checked against. Read this before touching any of it; add
to the decision log below in the same commit as the change.

Status (2026-12-10): **rule changed; the drag shape (#124) parked until BeamNG fixes its air (#126), decision 5.** AGENTS.md used to say "BeamNG's own physics flies
the plane; this mod never writes a flight model." dark changed it on 2026-12-10: the game gives no way to change its
aero model short of modding the game itself, so we correct a plane where BeamNG's physics can't make it fly like the
real one, as little as needed, from real data, and log each change here. So far everything lives only in dark's
local, unshared copy of one plane mod (the 737-100, `LOCAL TWEAK` comments). Still to decide on #124: whether
corrections stay per plane, move into BeamNG.Flight as a force every plane gets with per-plane constants in its
profile, or become a flight-model mod of their own that works on any plane without editing it.

## How BeamNG flies a plane (what we found)

- **Lift and drag** come from the jbeam's triangles: each triangle block has `dragCoef` / `liftCoef` / `stallAngle`,
  and the game turns airflow over each triangle into force with its air density. Drag then grows with dynamic
  pressure (IAS²) and nothing else: no induced drag from making lift, no rise near Mach 0.75. Measured on the 737-100
  at 12,000, 22,000 and 32,000 ft: 29.7 kN × (IAS / 220 kt)² within a few percent (flight 3).
- **Thrust** comes from each plane's own script, usually `obj:applyForce`, which pushes for one physics step only
  (2000 Hz); called from a controller's `updateFixedStep` (100 Hz) it averages a twentieth (docs/QUIRKS.md).
- **The air**: temperature follows the standard atmosphere (but with no tropopause); density falls faster with
  height (19% thinner at 32,000 ft, 21% at 35,000; the model and data: docs/game-air.md). Nothing lets a mod change the air's density; aero forces and `getRelativeAirDensity`
  both use the game's.
- **Engines**: a stock `combustionEngine` used as a stand-in loses torque (so rpm) with density, on top of anything
  the plane's script does.

## Levers we control (the baseline)

What a mod can change from Lua without editing the plane mod's files. These are the building blocks for the shared
layer (#125); a plane's profile then says which it uses and with what numbers. Details and how each was found:
docs/QUIRKS.md.

| Lever | How | Good for | Status |
|---|---|---|---|
| Triangle coefficients | not in place: `obj:setTriangle(cid, …)` adds a copy and leaves the original (tested). Left to test: break the original and add a scaled copy, or change the values at spawn before the physics is built | drag / lift scale per plane or per block, density correction (× ISA / game density), Mach drag rise | open (#125) |
| A force | `obj:applyForce` every physics step (`onPhysicsStep`), spread over the nodes by mass for no pitching moment | induced drag, thrust | used for the 737's thrust (local copy) |
| The engine's density cut | the stock `combustionEngine`'s `intakeAirDensityCoef` (set from `getRelativeAirDensity`) | cancel or replace it when thrust is ours | cancelled in the 737's local copy |
| The air | none: density, pressure and temperature have getters only; the map's sea-level temperature is world-wide and BeamNG.Earth's | correct it through the triangles instead | no lever |
| Wind, gravity | `obj:setWind`, `obj:setGravity` (the game's weather already sets wind) | not needed so far | |

## Testing in a plane mod's copy

When dark asks for a change to a plane mod's own files (e.g. #115): only in a local unpacked copy in
`<user folder>/mods/unpacked/`, the original zip moved outside `mods/`; never in this repo, never shared (many mods
forbid redistributing changes). Mark each change `LOCAL TWEAK (BeamNG.Flight testing, dark, <date>):` with what, why
and the author's original line; note the version flown in the plane's `planes/<model>.md` and flight files.
`grep -rn 'LOCAL TWEAK'` lists them. Players get the same changes only as a patch on their own copy (#130).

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
   32,000 ft. Compare against real figures at the ISA height with the same density (game 32,000 ft ≈ ISA 37,200 ft).

4. **2026-12-10, the rule (dark).** "Never write a flight model" becomes "correct BeamNG's physics where it can't
   match the real plane, as little as needed, from real data, logged here". Why: the triangle aero has no induced
   drag and no Mach rise, nothing can change the game's air density, and plane mods' own thrust scripts vary widely
   (the 737's was a twentieth off by a timing detail); the only alternative is modding the game itself.

5. **2026-12-10, keep drag × 0.4; park the drag shape until BeamNG fixes its air (dark, #124).** The drag scale
   stays as tuned at 220 kt / 12,000 ft: approach, climb and the autopilot's speeds are right, cruise is about 1.4×
   too draggy (tops out at Mach 0.70). Tuning for cruise instead (about × 0.29) would leave low speeds about 30% too
   clean (lift / drag near 17.5, floats, can't descend and slow down, too fast low down); a sluggish cruise is the
   kinder error. Why wait: the game's air is up to 19% thin at cruise heights and no mod can set it (QUIRKS), which
   skews what the plane does at height (flies about 5,000 ft high) more than the drag shape does, and the cruise fit
   would have to be redone once BeamNG fixes it. Reported to BeamNG: #126. Then #124: induced and Mach drag as a
   force (the triangle rewrite doesn't work in flight, #125), corrections written in IAS, Mach and weight.

## Data and tools

- Flight data per plane: `lua/ge/extensions/beamngFlight/planes/<model>/YYYY-MM-DD-flight-N.md` (737-100: flight 3).
- The flight recorder and `dev/flightlog.py` (#120): steady level points give drag = thrust directly.
- Real-world sources: docs/references/jet-engines.md.
