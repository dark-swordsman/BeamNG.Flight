# BeamNG.Earth API wish list

What we'd want added to BeamNG.Earth's modding API (`beamngEarth_api`), kept here instead of filed upstream one by
one (dark, 2026-12-06), so we don't clutter their repository with requests only we need.

## How this list works

- **Add a wish** whenever we hook one of BeamNG.Earth's internals or work around something its API lacks (route 1 in
  AGENTS.md). Write the call we'd want (name, arguments, what it returns), what we do meanwhile and where.
- **Tally** each time we run into it again: a dated line with the issue and what we needed. Also list other people's
  requests on their repository that the same call would serve.
- **Escalate** to an issue on TecnaGamer/BeamNG.Earth (dark decides when) when:
  - a hook breaks (their internals changed under us): that wish goes up at once;
  - a wish keeps coming back (several tallies, or others asking for the same);
  - and then ask for the whole theme in one go, not one call: a broader, comprehensive API change done in one shot
    is more useful to them and to other add-ons than single calls.
- Frame a request as what add-ons in general would get from it, with BeamNG.Flight as one example user.
- When a wish is filed, link the upstream issue here; when it ships, move our code to it and drop the wish.

## Map: tiles and imagery credits

**Wanted:** map tiles for add-ons, as BeamNG.Earth's world map and in-vehicle map get them.

- `api.mapTiles(list)` → the tiles of `list` (`{ {z, x, y, layer}, ... }`, slippy-map web mercator, layers `sat`,
  `map`, `labels`) whose file is there, with their paths (`{ {key, path, stand-in?}, ... }`); asks the server for the
  rest. Each caller (add-on) keeps its own list: today `beamngEarth_settings.mapTiles` keeps one list for the server,
  so two maps asking at once cancel each other's tiles (their own world map and in-vehicle map do this to each other
  too).
- `api.imageryCredits(s, w, n, e)` → the imagery sources over that lat / lon box, each with its full credit and a
  **short name** ("USDA NAIP", "Sentinel-2"), so a small map can credit its sources on one line (CC BY asks for it).
- `has('mapTiles')`, `has('imageryCredits')`.

**Meanwhile:** `lua/ge/extensions/beamngFlight/tiles.lua` hooks `beamngEarth_settings.mapTiles` / `mapTilePath` and
`beamngEarth_core.creditsByArea`, checked before use. We show full credit names, as many as fit.

**Tally:**
- 2026-12-06, #32: the MFD map's TOPO / SAT base map and its imagery credits.

**Others asking (would be served by it):** TecnaGamer/BeamNG.Earth #1464 (road labels in the minimap), #1186
(minimap zoom), #746 (OSM minimap): add-ons could build those minimaps on tiles.

## Ground: heights over an area

**Wanted:** `api.groundGrid(lat, lon, radius, spacing)` → ground heights (m, comparable with `pose().alt`) on a
lat / lon grid, from BeamNG.Earth's elevation data at a zoom matching the spacing, answered at once or by callback.
Today `api.groundHeight(x, y)` answers point by point from a 16 m lattice fetched at ~2000 corners a second shared by
every caller, 4 corners a new point (docs/QUIRKS.md).

**Meanwhile:** `lua/ge/extensions/beamngFlight/terrain.lua` samples `groundHeight` on a lat / lon-locked grid with its
own budget (300 points a second, ~1200 of the 2000 corners while filling).

**Tally:**
- 2026-12-06, #32: the MFD map's terrain shading (works; a 40 x 40 grid fills in ~6 s).

## Traffic: other aircraft

**Wanted:** `api.airTraffic(lat, lon, radius)` → live aircraft round a point (`{ id, lat, lon, alt, track, gs, vs,
callsign, type }`) and an event when the list changes. Live air traffic (`beamngEarth_airtraffic`) is internal only.

**Meanwhile:** nothing yet; #34 plans to hook `beamngEarth_airtraffic.mapItems()` first.

**Tally:**
- 2026-12-06, #34: planned (traffic layer and page), not built.

## Not API: behaviour we'd want changed

Things in how BeamNG.Earth behaves rather than missing calls; same tally and escalation rules.

- Wind and weather written in steps (2 to 4 Hz): smoothing. #44.
- A hitch at each rebase on fast jets. #43.
- The core limit setting overridden by its load / catch-up boost: already filed upstream, TecnaGamer/BeamNG.Earth
  #1643.
