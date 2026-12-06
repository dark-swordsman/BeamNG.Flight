# Imagery credits with short names

Theme: map. Kind: API. State: hooked.

**Wanted:** `api.imageryCredits(s, w, n, e)` → the imagery sources over that lat / lon box, each with its full credit
and a **short name** ("USDA NAIP", "Sentinel-2"), so a small map can credit its sources on one line (CC BY asks for
it). `has('imageryCredits')`. Their credits are free text written for people; a short form can't be derived reliably
(tried, 2026-12-06: entries such as "Contains information licensed under ... (LidarBC orthophotos)").

**Meanwhile:** `lua/ge/extensions/beamngFlight/tiles.lua` (`M.credits`) hooks `beamngEarth_core.creditsByArea`,
checked before use; the map shows full names, as many as fit, then "(N more; click)".

**Tally:**
- 2026-12-06, #32: the MFD map's satellite credits.

**Others asking:** none seen. Any add-on showing their imagery needs it.
