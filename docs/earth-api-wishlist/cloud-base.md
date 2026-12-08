# Cloud cover and cloud base in the weather

Theme: weather. Kind: API. State: noted.

**Wanted:** `beamngEarth_api.weather()` to also give the cloud cover (0-1, or oktas) and the cloud base (m above the
ground, or the ceiling: the lowest layer covering more than half the sky). BeamNG.Earth already has both (its weather
sets the cloud cover and passes the cloud base above the ground to its sky, `weather.lua` / `beamngEarth_sky`). Add-ons
that care about flying (ceilings, VFR / IFR conditions, weather reports) or about lighting would use it.

**Meanwhile:** approach lights come on by day only by the visibility (5 miles or less); the ceiling half of the rule
(ceiling under 1000 ft, FAA JO 7110.65 3-4-5) is left out (`lua/ge/extensions/beamngFlight/lights.lua`,
`updateMaterials`). The beacon by day below VFR (#60) and ATIS (#61) will want it too.

**Tally:**
- 2026-12-07, #59: approach lights by day when the ceiling is under 1000 ft.

**Others asking:** none seen.
