# Live air traffic

Theme: traffic. Kind: API. State: planned hook.

**Wanted:** `api.airTraffic(lat, lon, radius)` → live aircraft round a point (`{ id, lat, lon, alt, track, gs, vs,
callsign, type }`) and an event when the list changes; and the other way, `api.airTrafficSet(id, { lat, lon, alt,
track, gs, vs, callsign, type })` / `api.airTrafficRemove(id)` so an add-on can have aircraft of its own drawn with
the same models, lights, contrails and map items (multiplayer players beyond BeamMP's draw range, an add-on's own AI
traffic). Live air traffic (`beamngEarth_airtraffic`) is internal only; it keeps positions in lat/lon and converts
them through the current anchor each frame, so rebases never misplace them.

**Meanwhile:** nothing yet; #34 plans to hook `beamngEarth_airtraffic.mapItems()` first.

**Tally:**
- 2026-12-06, #34: planned (traffic layer and page), not built.
- 2026-12-15, #150: other BeamMP players' planes when far (BeamNG.Earth switches their vehicles off past its range).

**Others asking:** none seen.
