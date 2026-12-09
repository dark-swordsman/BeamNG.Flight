# Weather at a place, not only at the player

Theme: weather. Kind: API. State: worked around.

**Wanted:** `beamngEarth_api.weatherAt(lat, lon, fn)` (or a batch of places): the same weather message the server
fetches for the player (Open-Meteo's current conditions), for another place, delivered later. And `api.weather()` to
give the fields its internal message already has: wind direction, dew point, surface pressure (with the ground's
elevation), cloud cover per level and the cloud base. Add-ons that report weather somewhere else (an airport's ATIS,
a destination's weather, a weather map) would use it.

**Meanwhile:** real METARs through our own companion add-on (docs/feature-specs/companion.md,
`companion/beamng_flight_companion.py`): better for airports anyway (observations, not a model), but the world's
weather (BeamNG.Earth's, at the player) and what the ATIS says can disagree.

**Tally:**
- 2026-12-09, #61 / #107: the ATIS of an airport up to 60 NM away needs that airport's weather, not the plane's.

**Others asking:** none seen.
