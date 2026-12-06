# Ground heights over an area

Theme: ground. Kind: API. State: worked around.

**Wanted:** `api.groundGrid(lat, lon, radius, spacing)` → ground heights (m, comparable with `pose().alt`) on a lat /
lon grid, from BeamNG.Earth's elevation data at a zoom matching the spacing, answered at once or by callback. Today
`api.groundHeight(x, y)` answers point by point from a 16 m lattice fetched at ~2000 corners a second shared by every
caller, 4 corners a new point (docs/QUIRKS.md).

**Meanwhile:** `lua/ge/extensions/beamngFlight/terrain.lua` samples `groundHeight` on a lat / lon-locked grid with its
own budget (300 points a second, ~1200 of the 2000 corners while filling).

**Tally:**
- 2026-12-06, #32: the MFD map's terrain shading (works; a 40 x 40 grid fills in ~6 s).

**Others asking:** none seen.
