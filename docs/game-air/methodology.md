# How BeamNG's air was measured

BeamNG.drive 0.40.6 (native Linux build), 2026-12-10. Every value below comes from the game's own Lua: the vehicle
getters `obj:getAirDensity()`, `obj:getRelativeAirDensity()`, `obj:getEnvPressure()`, `obj:getEnvTemperature()`,
`obj:getDensityAtNode(n)` and `obj:getAltitude()`, and the game engine (GE) side's `core_environment`. Results and the
model they fit: [`../game-air.md`](../game-air.md). Data: the CSV files in this folder. Chart: [`chart.png`](chart.png)
([`chart.html`](chart.html) has values on hover).

Reported to BeamNG on 2026-12-10: [forum thread](https://www.beamng.com/threads/air-density-falls-off-too-fast-with-height-and-doesnt-match-pressure-temperature-0-40-6.113078/).

## Reproduce it

On Small Grid with any vehicle, in the Lua console:

```lua
-- GE context: hold the vehicle still and put it at 9,781 m
local v = getPlayerVehicle(0); local p = v:getPosition(); local r = quat(v:getRotation())
v:queueLuaCommand('obj:setGravity(0)'); v:setPositionRotation(p.x, p.y, 9781, r.x, r.y, r.z, r.w)
```

```lua
-- vehicle context
print(obj:getPosition().z, obj:getAirDensity(), obj:getEnvPressure(), obj:getEnvTemperature())
-- 9781  0.3436  34312  224.57   (the standard atmosphere at 9,781 m: 0.424 kg/m³, 27.3 kPa, 224.57 K)
```

## Setup

A vehicle spawned on Small Grid (flat, ground at z = 0, no wind): the 737-100 plane mod for the sweeps, and a stock
pickup and the stock `metal_box` prop for the checks below. Gravity on the vehicle set to 0 (`obj:setGravity(0)`) so it
hangs still where it's put. Gravity doesn't change the air values: the density at 1,000 m was the same with g = 9.81,
5 and 0.

## Height sweep

From GE Lua, teleport the vehicle with `veh:setPositionRotation(x, y, z, …)` to every 100 m of z from 100 to 13,000 m
(and every 2 km from 14 to 46 km), wait 0.15 s, then in the vehicle's Lua read `obj:getPosition().z`,
`obj:getAltitude()`, `obj:getAirDensity()`, `obj:getRelativeAirDensity()`, `obj:getEnvPressure()` and
`obj:getEnvTemperature()`. The vehicle's speed stayed under 0.03 m/s at every reading, and the height is read together
with the values, so each value belongs to the height recorded with it.

Files: `sweep-0C.csv`, `sweep-15C.csv`, `sweep-30C.csv` (100 to 13,000 m every 100 m) and `sweep-15C-high.csv` (14 to
46 km every 2 km). Columns: z (m), altitude (`getAltitude`), rho (kg/m³), rel (rho / 1.225), p (Pa), T (K).

## Sea-level temperature

The same sweep with the map's temperature set to 0, 15 and 30 °C through
`core_environment.setTemperatureProfile({averageC = …})`, confirmed with `core_environment.getTemperatureK()` and the
temperature read at sea level. (`be:setSeaLevelTemperatureK` alone is overwritten by `core_environment` every frame.)

## Finding the formula

Successive 100 m steps are constant within each stretch: at 15 °C, density falls exactly 0.01176 kg/m³ per 100 m from
0 to 5,200 m, then exactly half that. So each quantity is piecewise linear. Fitting a straight line to each stretch and
intersecting them puts the corners at 5,208.2 and 10,416.4 m for density and 5,944.2 and 11,888.4 m for pressure,
where the values are exactly ½ and ¼ of sea level. The corner heights scale with the sea-level temperature in kelvin:
18.075 m/K for density and 20.629 m/K for pressure, at all three temperatures.

The resulting model, with T₀ the sea-level temperature in K and z in m:

- T = T₀ − 0.0065 z (no tropopause; clamped at 2.73 K, about 44 km up)
- ρ = 1.225 · 2ⁱ · (1 + f) and p = 101,325 · 2ⁱ · (1 + f), where i + f = −z / (18.075 T₀) for density and
  −z / (20.629 T₀) for pressure, i a whole number and 0 ≤ f < 1 (exact at powers of two, linear in between)

It reproduces every reading to within 0.01% from 100 m to 22 km. Above about 22 km the density alone drops further,
to 0 at about 44 km.

## Height or height above the ground

On Utah: the same z (400 m) over ground at 135, 173 and 297 m gives identical values, and on the ground at z = 138 m
the density fits z = 138, not 3 m above the ground. `getAltitude()` equals z everywhere.

## Per node

With the plane pointed straight up (nodes spread over 29 m of height), `obj:getDensityAtNode(n)` is the same for all
1,594 nodes and equals `getAirDensity()`: one value per vehicle.

## Other vehicles

A stock pickup and the `metal_box` give the same density, pressure and temperature as the plane mod to every digit
at 500, 3,000, 6,000, 9,781 and 12,000 m. No installed mod sets the air: only BeamNG.Earth sets the sea-level
temperature, and only on its own maps.

## What the aero uses

The vehicle held at a height (gravity 0), a sideways wind set with `obj:setWind(w, 0, 0)`, and its sideways
acceleration taken from two velocity readings about 0.3 s apart. The wind is blown both ways and the two results
halved, which cancels any force not from the wind (engine thrust). Each reading is scaled by (w / (w − v))² for the
speed v the vehicle has already picked up from the wind.

Wind speeds were chosen so that ½ρw², with the reported ρ at 15 °C, is the same at each height: 30 m/s at 1,000 m,
39.6 at 5,000 m and 53.9 at 9,781 m (about 500 Pa), then double those (about 2,000 Pa).

| Vehicle | 1,000 m | 5,000 m | 9,781 m | Spread |
|---|---|---|---|---|
| `metal_box`, about 500 Pa | 4.602 m/s² | 4.605 | 4.608 | 0.15% |
| `metal_box`, about 2,000 Pa | 18.37 m/s² | 18.38 | 18.40 | 0.14% |
| 737-100, about 500 Pa (not drift-corrected) | 0.411 m/s² | 0.417 | 0.418 | 2% |
| 737-100, about 2,000 Pa (not drift-corrected) | 1.549 m/s² | 1.590 | 1.621 | 5% |

On the rigid box the force is equal at equal ½ρw² within 0.15%, and four times the dynamic pressure gives 3.99 times
the force. With the standard atmosphere's density, the 9,781 m readings would be 23% higher. So the aero uses the
reported density. The plane mod's larger spread comes from it drifting with the wind and its structure flexing under
load.

## Other maps

On a BeamNG.Earth map (real sea-level temperature 22.9 °C, gravity 9.79), readings at z = 2,184 m and 9,781 m match
the same model to 0.001%.

## Real air for comparison

The standard atmosphere (ISA), started from the same sea-level temperature and 101.325 kPa: temperature falling
6.5 K/km to 11,000 m, then constant; p = p₀ (T / T₀)^5.256 below 11,000 m and exponential above; ρ = p / (287.05 T).
At 15 °C this is the ISA itself; for 0 and 30 °C it is the ISA shifted by the temperature difference, the usual way
to compare non-standard days.
