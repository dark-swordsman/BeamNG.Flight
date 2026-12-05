-- What the MFD's moving map draws from the airport database (docs/feature-specs/nav-unit.md "The map", #30): the
-- airports and runways around a point, as compact arrays. The UI asks (beamngFlight_core.map) only when its view has
-- moved past a margin or the range changed, so this runs a few times a minute, not every frame.

local M = {}

local MAX_AIRPORTS = 400   -- most airports in one answer: the biggest kinds first, then the nearest
local RANK = { large_airport = 1, medium_airport = 2, small_airport = 3, seaplane_base = 4, heliport = 5 }
local KIND = { large_airport = 'L', medium_airport = 'M', small_airport = 'S', seaplane_base = 'W', heliport = 'H' }

-- airports within radius m of lat / lon (filter as airports.nearest):
-- { lat, lon, r, more (true when MAX_AIRPORTS cut some), ident = {}, la = {}, lo = {}, k = {} (kind letters),
--   rw = { lat1, lon1, lat2, lon2, ... } (runways with both ends known) }
function M.view(airports, lat, lon, radius, filter)
  local found = airports.within(lat, lon, radius, filter)
  for _, f in ipairs(found) do f.rank = RANK[airports.kind(f.i)] or 6 end
  table.sort(found, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.dist < b.dist end)
  local out = { lat = lat, lon = lon, r = radius, more = #found > MAX_AIRPORTS, ident = {}, la = {}, lo = {}, k = {},
    rw = {} }
  for n = 1, math.min(#found, MAX_AIRPORTS) do
    local i = found[n].i
    local la, lo = airports.latLon(i)
    out.ident[n], out.la[n], out.lo[n], out.k[n] = airports.ident(i), la, lo, KIND[airports.kind(i)] or 'S'
    if found[n].rank <= 4 then   -- (heliports' pads aren't runways worth drawing)
      local a = airports.get(i)
      for _, r in ipairs(a and a.runways or {}) do
        local e1, e2 = r.ends[1], r.ends[2]
        if e1.lat and e1.lon and e2.lat and e2.lon then
          local rw = out.rw
          rw[#rw + 1], rw[#rw + 2], rw[#rw + 3], rw[#rw + 4] = e1.lat, e1.lon, e2.lat, e2.lon
        end
      end
    end
  end
  return out
end

return M
