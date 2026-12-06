# Live air traffic

Theme: traffic. Kind: API. State: planned hook.

**Wanted:** `api.airTraffic(lat, lon, radius)` → live aircraft round a point (`{ id, lat, lon, alt, track, gs, vs,
callsign, type }`) and an event when the list changes. Live air traffic (`beamngEarth_airtraffic`) is internal only.

**Meanwhile:** nothing yet; #34 plans to hook `beamngEarth_airtraffic.mapItems()` first.

**Tally:**
- 2026-12-06, #34: planned (traffic layer and page), not built.

**Others asking:** none seen.
