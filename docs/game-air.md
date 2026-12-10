# The game's air

Reported to BeamNG on 2026-12-10 (#126): [forum thread](https://www.beamng.com/threads/air-density-falls-off-too-fast-with-height-and-doesnt-match-pressure-temperature-0-40-6.113078/).

What BeamNG.drive's atmosphere is, measured (#126, 2026-12-10, BeamNG.drive 0.40.6). The physics flies every plane
in this air, so it sets how high a plane really "is" for its wings and engines. Where this matters to the flight
model: `docs/feature-specs/flight-model.md`. Short form: `docs/QUIRKS.md`.

![The game's density, density against real air's, pressure and temperature by altitude, at 0, 15 and 30 °C at sea level](game-air/chart.png)

`docs/game-air/chart.html` is the same chart with values on hover.

## The model

What the vehicle VM reports (`obj:getAirDensity()`, `getRelativeAirDensity()`, `getEnvPressure()`,
`getEnvTemperature()`) at world height z (m), with T₀ the map's sea-level temperature in kelvin:

- **Temperature**: T = T₀ − 0.0065 z. No tropopause: it keeps falling above 11,000 m (the standard atmosphere
  stops at 216.65 K) and is clamped at 2.73 K (from about 44 km up).
- **Density**: 1.225 kg/m³ at sea level whatever the temperature, halving every 18.075 × T₀ metres (5,208 m at
  15 °C), with **straight lines between the halvings**: at 15 °C, 1.225 → 0.6125 at 5,208 m → 0.30625 at
  10,416 m → 0.153 at 15,625 m. In between it's linear in z: ρ = 1.225 · 2ⁱ · (1 + f), where i + f = −z / (18.075 T₀), i
  a whole number and 0 ≤ f < 1. That is the shape of a fast approximation of an exponential (exactly right at
  powers of two, linear in between). Above about 22 km a further factor takes the density down to 0 at about
  44 km (it reaches 0 together with the temperature clamp).
- **Pressure**: the same shape, 101,325 Pa at sea level, halving every 20.629 × T₀ metres (5,944 m at 15 °C).
- `getRelativeAirDensity()` = density / 1.225. `getDensityAtNode(n)` is the same value at every node (one per
  vehicle, at the vehicle's position). `getAltitude()` is the world z, not height above the ground.
- Gravity changes nothing (density at 1,000 m with g 9.81, 5 and 0 was the same).

The model matches every reading to within 0.01% from 100 m to 22 km at 0, 15 and 30 °C at sea level (sweeps on Small
Grid), and the spot checks on Utah and BeamNG.Earth. `python3 dev/airsweep.py --check` runs it against the game: run it after a BeamNG update to
see whether the air changed.

## Why it's wrong

- **Too thin up high.** Density falls faster with height than the standard atmosphere's (ISA): 4% thinner at
  10,000 ft, 14% at 20,000 ft, 21% at 35,000 ft (table below). The straight lines between halvings make it
  uneven too: the gap to the ISA shrinks just above each knot (40,000 ft is closer than 35,000).
- **Sea-level temperature doesn't change sea-level density.** Real air at 101,325 Pa is 1.292 kg/m³ at 0 °C and
  1.164 at 30 °C; the game's is 1.225 at both. The temperature only stretches the curve with height.
- **Density, pressure and temperature don't fit one gas.** p / (ρT) should be 287 J/(kg·K) everywhere; the game's
  runs from 287 at sea level to 467 at 35,000 ft. Density falls faster with height than pressure, which real air
  cooling with height can't do.
- **No tropopause**: above 36,089 ft the temperature keeps falling.

At 15 °C at sea level (from the model; the readings agree):

| ft | m | game ρ | ISA ρ | game / ISA | ISA height with the game's ρ (ft) | game p (kPa) | ISA p | game T (K) | ISA T | p / (ρT) |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 1.225 | 1.225 | 1.00 | 0 | 101.3 | 101.3 | 288.1 | 288.1 | 287 |
| 5,000 | 1,524 | 1.046 | 1.056 | 0.99 | 5,307 | 88.3 | 84.3 | 278.2 | 278.2 | 304 |
| 10,000 | 3,048 | 0.867 | 0.905 | 0.96 | 11,362 | 75.3 | 69.7 | 268.3 | 268.3 | 324 |
| 15,000 | 4,572 | 0.687 | 0.771 | 0.89 | 18,467 | 62.4 | 57.2 | 258.4 | 258.4 | 351 |
| 20,000 | 6,096 | 0.560 | 0.653 | 0.86 | 24,419 | 50.0 | 46.6 | 248.5 | 248.5 | 359 |
| 25,000 | 7,620 | 0.471 | 0.549 | 0.86 | 29,275 | 43.5 | 37.6 | 238.6 | 238.6 | 387 |
| 30,000 | 9,144 | 0.381 | 0.458 | 0.83 | 34,900 | 37.0 | 30.1 | 228.7 | 228.7 | 425 |
| 35,000 | 10,668 | 0.299 | 0.380 | 0.79 | 40,188 | 30.5 | 23.8 | 218.8 | 218.8 | 467 |
| 40,000 | 12,192 | 0.254 | 0.302 | 0.84 | 43,567 | 24.7 | 18.8 | 208.9 | 216.6 | 465 |

So a plane at 35,000 ft flies in the density of the ISA's 40,000 ft.

## What the physics uses

The reported density is the one the aero uses, exactly. Test: a vehicle held still (gravity 0) on Small Grid at 15 °C,
a sideways wind set with `obj:setWind`, its sideways acceleration measured from two velocity readings about 0.3 s
apart, the wind blown both ways and halved (cancels engine thrust), and each reading scaled by (w / (w − v))² for the
speed v the vehicle has already picked up from the wind. Wind speeds chosen so ½ρw² (with the game's ρ) is the same at
each height: 30 m/s at 1,000 m, 39.6 at 5,000 m, 53.9 at 9,781 m (about 500 Pa), and double those (about 2,000 Pa).

- A rigid prop (the stock `metal_box`): 4.602, 4.605, 4.608 m/s² at about 500 Pa and 18.37, 18.38, 18.40 m/s² at
  about 2,000 Pa, equal within 0.15%; four times the dynamic pressure gave 3.99 times the force. With the ISA's density
  the 9,781 m ones would have been 23% higher. So aero force follows the reported density × v².
- The 737-100 (uncorrected for its drift): 0.411, 0.417, 0.418 m/s² and 1.549, 1.590, 1.621 m/s², within 2% and 5%.
  The spread is the plane drifting with the wind and its structure flexing under load (at 1,000 m, 120 m/s gave 3.2
  times the 60 m/s force, not 4); the box shows the air itself is consistent.

The air values themselves don't depend on the vehicle: the stock `pickup` and the `metal_box` read the same density,
pressure and temperature as the 737 to every digit at 500, 3,000, 6,000, 9,781 and 12,000 m (`dev/airsweep.py --check`).
No installed mod sets them (only BeamNG.Earth sets the sea-level temperature, on its own maps).

The stock `combustionEngine` sets `intakeAirDensityCoef = obj:getRelativeAirDensity()` in its `updateGFX`
(`lua/vehicle/powertrain/combustionEngine.lua` ~616), so engines see the same thin air. (The 737-100's local test
copy resets it to 1 on purpose, #115.)

## How it was measured

The full method, step by step, with a snippet to reproduce it: [`game-air/methodology.md`](game-air/methodology.md).

`dev/airsweep.py` (it holds the vehicle with gravity 0, teleports it with `setPositionRotation`, waits 0.15 s and
reads). Data in `docs/game-air/`: `sweep-0C.csv`, `sweep-15C.csv`, `sweep-30C.csv` (100 to 13,000 m every 100 m,
smallgrid, sea-level temperature set with `core_environment.setTemperatureProfile({averageC = …})`) and
`sweep-15C-high.csv` (14 to 46 km every 2 km). Columns: z (m), getAltitude, density (kg/m³), relative density,
pressure (Pa), temperature (K).

- The knots: fitting a line to each straight stretch and intersecting them gives density knots at 5,208.2 and
  10,416.4 m and pressure knots at 5,944.2 and 11,888.4 m (15 °C), with values exactly half and a quarter of sea
  level. At 0 / 15 / 30 °C the first halving heights are 4,937 / 5,208 / 5,479 m (density) and 5,635 / 5,944 /
  6,254 m (pressure): 18.07 and 20.63 m per kelvin each time.
- Height above ground: Utah (sea level 35.8 °C there), the same z of 400 m over ground at 135, 173 and 297 m read
  the same density, and on the ground at z 138 m (3 m above it) the density fits z = 138.
- BeamNG.Earth (sea level 22.89 °C, its gravity 9.79): z 2,184 m and 9,781 m matched the model to 0.001%. Earth's
  world z is height above sea level, so its maps get the same air at the same altitude.

The density is worked out in the closed engine library (`libbeamng`), so the formula behind these numbers is
inferred from the readings, not read from code.
