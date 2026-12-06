# Map tiles

Theme: map. Kind: API. State: hooked.

**Wanted:** map tiles for add-ons, as BeamNG.Earth's world map and in-vehicle map get them.

- `api.mapTiles(list)` → the tiles of `list` (`{ {z, x, y, layer}, ... }`, slippy-map web mercator, layers `sat`,
  `map`, `labels`) whose file is there, with their paths (`{ {key, path, stand-in?}, ... }`); asks the server for the
  rest. `has('mapTiles')`.
- Each caller (add-on) keeps its own list: today `beamngEarth_settings.mapTiles` keeps one list for the server, so two
  maps asking at once cancel each other's tiles (their own world map and in-vehicle map do this to each other too).

**Meanwhile:** `lua/ge/extensions/beamngFlight/tiles.lua` (`M.ask`) hooks `beamngEarth_settings.mapTiles` and
`mapTilePath`, checked before use.

**Tally:**
- 2026-12-06, #32: the MFD map's TOPO / SAT base map.

**Others asking:** TecnaGamer/BeamNG.Earth #1464 (road labels in the minimap), #1186 (minimap zoom), #746 (OSM
minimap): add-ons could build those minimaps on tiles.
