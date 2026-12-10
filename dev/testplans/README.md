# Test plans (development only, #123)

Scripted test flights for the dev mod's test pilot (`beamngFlightDev_testpilot`,
`dev/beamng_flight_dev/lua/ge/extensions/beamngFlightDev/testpilot.lua`, whose top comment says how it flies them).
On a plain sandbox map (smallgrid), with the plane spawned at the origin:

    python3 dev/remote.py plan start dev/testplans/737-steps.json
    python3 dev/remote.py plan status
    python3 dev/remote.py plan stop
    python3 dev/flightlog.py          # the recording it made, summarized per stage

A plan is JSON. Units as on the panel: ft, kt, ft/min, degrees.

```json
{
  "name": "737 steps",
  "model": "737_100",
  "start": { "alt_ft": 12000, "ias_kt": 220, "hdg": 0, "throttle": 0.7 },
  "guards": { "min_ias_kt": 135, "max_ias_kt": 300, "min_alt_ft": 2000, "damage_J": 500, "radius_km": 60 },
  "stages": [
    { "name": "settle", "until": { "steady": "ias", "rate": 1, "for_s": 30 }, "max_s": 300 },
    { "name": "spd 200", "spd": 200, "until": { "steady": "ias", "rate": 1, "for_s": 30 }, "max_s": 300 },
    { "name": "climb", "alt": 13000, "vert": "FLC", "until": { "reach": "alt" }, "max_s": 300 }
  ]
}
```

- `model`: optional; the plan refuses another vehicle.
- `start`: where the cruise start puts the plane: `alt_ft` and `ias_kt` (needed), `hdg` (0), `pitch` (2 deg nose up),
  `throttle` (the lever before SPD takes over), `behind_km` (30: placed that far back from the origin against
  the heading, so it crosses the origin and has a long straight run before the first turn-back), or `x` / `y` (m).
- `turnback_pauses`: optional, `true` by default: a turn-back pauses the stage's clock (the turn isn't part of the
  stage's test). `false` keeps it running, so `max_s` bounds the stage's whole time, turn included.
- `guards`: optional. Defaults: `min_ias_kt` the profile's `protectIas`, `max_ias_kt` 1.3 × the plan's highest speed,
  `min_alt_ft` 2,000, `damage_J` 500 (growth since the start), `radius_km` 60 (the turn-back). The bank and pitch
  limits are the profile's `tripBank` / `tripPitch`.
- A stage's targets: `spd` (kt, SPD on) or `throttle` (0..1, SPD off); `hdg`; `alt` with `vert` `FLC` (default) or
  `VS` (and `vs`, ft/min); or `vert` `ALT` alone to hold the altitude it's at.
- `until`: `{ "steady": "ias" | "alt" | "vs" | "hdg", "rate": per minute, "for_s": s }` (the rate is taken over the
  last 10 s), `{ "reach": "ias" | "alt" | "hdg", "within": … }` (the stage's own target; within defaults: 2 kt,
  50 ft, 2 deg), or `{ "time_s": s }`. `max_s`: after that long the stage gives up (a warning in the log) and the
  plan goes on.
