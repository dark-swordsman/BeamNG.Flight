# Milestone 1: instruments

A primary flight display (PFD) UI app for any plane, built on the sources / flight state design in
`docs/ARCHITECTURE.md`.

## What dark sees

The PFD, drawn on a canvas inside the full-screen "BeamNG.Flight" app (category BeamNG.Flight; bottom centre by
default), display-only:

- centre: attitude: sky / ground split by the horizon, rotated by bank, moved by pitch; pitch ladder every 5°; bank
  scale (10, 20, 30, 45, 60°) with a pointer; slip indicator under the pointer; a fixed aircraft symbol.
- left: airspeed tape, knots (IAS), with a readout box; ground speed below it.
- right: altitude tape, feet, with a readout box; vertical speed in ft/min beside it (number and a bar).
- bottom: heading tape, degrees true, with a readout box.
- top corners: AoA and g.
- bottom line: sources, each with a dot (green ok, amber inactive, red error) and, when not ok, the reason.
- Any vehicle gets the display (#169, from player feedback: many plane mods have their own controls, and measuring
  needs none of them). No vehicle: it greys out and says "No vehicle".

## Fields (SI; see `fields.lua`)

| field | unit | source order | how |
|---|---|---|---|
| `ias` | m/s | probe | forward component of air-relative velocity (`getVelocity() - getFlow()`) × √(ρ / 1.225), ρ = `getDensityAtNode(0)` |
| `tas` | m/s | probe | length of air-relative velocity |
| `gs` | m/s | probe, world | horizontal ground speed |
| `vs` | m/s | probe, earth, world | world vertical velocity |
| `alt` | m | earth, world | earth: `pose().alt`; world: the vehicle's z |
| `heading` | deg true | earth, probe | earth: `pose().heading`; probe: world-frame heading (true north only at BeamNG.Earth's anchor) |
| `pitch`, `roll` | deg | probe | from the forward and up vectors: pitch = asin(f.z), roll = atan2(−r.z, u.z), r = f × u; nose up and right wing down positive |
| `aoa`, `slip` | deg | probe | air-relative velocity in the body frame |
| `g` | g | probe | (acceleration − gravity) · up / \|gravity\|, smoothed |
| `lat`, `lon` | deg | earth | `pose()` |
| `agl` | m | earth | `pose().z − groundHeight(pose().x, pose().y)` (API 1.13): the vehicle's position above bare terrain |
| `ra` | m | (core) | `agl` minus the plane model's zero (SYS > SETUP, ZERO RA while parked): 0 on the wheels |

Radar altitude (#41), as real units: a readout low right in the attitude area below 2,500 ft AGL (`SETTINGS.raMaxFt`,
50 ft hysteresis), in 10 ft steps above 200 ft, 5 ft above 50, 1 ft below; and the ground as a hatched brown band on
the altitude tape. Its label is amber while the plane has no zero. Differs from real: terrain only (no buildings or
trees), and the zero is set by the pilot (on real aircraft it's fixed at installation).

`alt` from BeamNG.Earth is very likely MSL (KAPA 17R: 5,795 ft against a published 5,800 ft; a check at VOBL is
pending, see `docs/QUIRKS.md`).

## Done when (in-game test)

1. ✓ Strato on a BeamNG.Earth runway: altitude reads the runway's published elevation within ~50 ft (2026-12-04); IAS ~0;
   pitch ≈ the tail-dragger's sit angle; status shows probe ok, earth ok.
2. ✓ (2026-12-04) In flight: IAS consistent with TAS and ground speed (105 kt IAS at 6,200 ft, GS 114); banking right
   tilts the horizon right-side-up (the ground rises on the side of the low wing) and the sky pointer (it turns with
   the horizon) moves left of the yellow top mark; climbing shows positive ft/min; heading agrees with BeamNG.Earth's map.
3. ✓ Open the 3D map: earth goes inactive ("map open"), the display keeps working on world values, back when closed.
4. ✓ (replace-in-place fixed, probe reload via Mod Dev Tools seamless) Switch to a car: "Not a plane". Back to the plane: the display returns within ~2 s. Ctrl+R (vehicle reload) and
   Ctrl+L (GE reload) both recover on their own.
5. (not yet tried) Off BeamNG.Earth (e.g. Gridmap): earth inactive ("not loaded"), altitude and heading from world.
