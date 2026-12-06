-- The MFD map's terrain layer (#32): ground elevations on a grid around the plane, for the map to shade by height
-- relative to the plane, as real units' relative terrain does (red: above the plane or less than 100 ft below it,
-- yellow: 100 to 1000 ft below; docs/references/map.md). The colouring is the UI's (it has the altitude each frame);
-- this only samples.
--
-- How: the grid's points are locked to latitude / longitude, on whole multiples of a step that is a power of two of
-- 1 arc second (chosen from the range), so each range's points are a subset of the next closer range's: one cache,
-- keyed by the point's arc seconds, serves every range, and points already sampled carry over as the plane flies.
-- Heights come from BeamNG.Earth's API, groundHeight(x, y) at the point's game coordinates (toGame), minus the
-- curvature drop toGame gives at height 0, so they compare with the flight state's alt. Past the loaded terrain block
-- BeamNG.Earth answers from a 16 m lattice it fetches from its server, 4 lattice corners a new point, capped at about
-- 2000 corners a second for every caller together (our radar altitude too). So we ask at most PER_S new points a
-- second, nearest the plane first: a 40 x 40 grid fills in about 6 s (measured 2026-12-06: 576 points, 1 km apart,
-- in ~3 s at full speed; a pass over known points ~0.7 ms). Sampling stops when the map stops asking (KEEP_S).
-- LATER: keep the samples on disk (the user folder, a file per 1 degree block): ground doesn't change, so a second
-- flight over an area would fill at once.
-- LATER: a coarse height grid in BeamNG.Earth's API (from its elevation data at a matching zoom) would fill at once
-- and leave its 16 m lattice alone (docs/earth-api-wishlist/ground-grid.md).

local M = {}

local N = 40          -- grid points across the view's diameter
local PER_S = 300     -- new points asked a second at most (x 4 lattice corners: well under BeamNG.Earth's 2000)
local KEEP_S = 3      -- s: no ask from the map for this long, stop sampling
local TRIES = 40      -- a point still nil after this many asks is given up (no elevation there, or off the world)
local MAX_CACHE = 100000  -- points kept at most (then all dropped and sampled afresh)
local NONE = -1e4     -- cache values at or below this: not known yet, counting asks down to NONE - TRIES
local ARCSEC = 1 / 3600

local cache, cached = {}, 0   -- "latSec,lonSec" -> elevation (m), false (none there), or an ask count (<= NONE)
local grid = nil      -- { k, stretch, i0, j0, nx, ny, order = { point indices, nearest first }, pending, asked }
local idle = math.huge
local allowance = 0
local cursor = 1

local function log2(x) return math.log(x) / math.log(2) end

-- the grid for a view of radius m around lat / lon (the same object while it still fits). Point (r, c) is at
-- lat (i0 + r) * dLat, lon (j0 + c) * dLon; dLat = 2^k arc seconds, dLon = dLat * stretch (a power of two, so the
-- points stay on whole arc seconds as the latitude band changes)
local function gridFor(lat, lon, radius)
  local cosLat = math.max(0.05, math.cos(math.rad(lat)))
  local k = math.max(0, math.floor(log2(2 * radius / N / 111195 / ARCSEC) + 0.5))
  local stretch = 2 ^ math.max(0, math.floor(log2(1 / cosLat) + 1e-9))   -- (1 below 60 degrees: cells a bit narrower than tall)
  local dLat = ARCSEC * 2 ^ k
  local dLon = dLat * stretch
  local rLat, rLon = radius / 111195, radius / (111195 * cosLat)
  local i0, j0 = math.floor((lat - rLat) / dLat), math.floor((lon - rLon) / dLon)
  local ny, nx = math.ceil(2 * rLat / dLat) + 1, math.ceil(2 * rLon / dLon) + 1
  if grid and grid.k == k and grid.stretch == stretch and grid.i0 == i0 and grid.j0 == j0 and grid.nx == nx
    and grid.ny == ny then return grid end
  local order = {}
  for r = 0, ny - 1 do for c = 0, nx - 1 do order[#order + 1] = r * nx + c end end
  local cr, cc = (ny - 1) / 2, (nx - 1) / 2
  local d = {}
  for _, p in ipairs(order) do d[p] = (math.floor(p / nx) - cr) ^ 2 + (p % nx - cc) ^ 2 end
  table.sort(order, function(a, b) return d[a] < d[b] end)
  cursor = 1
  return { k = k, stretch = stretch, i0 = i0, j0 = j0, nx = nx, ny = ny, dLat = dLat, dLon = dLon, order = order,
    pending = true }
end

-- a grid point's cache key: its whole arc seconds
local function key(g, i, j) return (i * 2 ^ g.k) .. ',' .. (j * 2 ^ g.k * g.stretch) end

-- the map asks (about once a second while the layer is on): the grid for its view, with what's known so far.
-- { lat0, lon0 (the south-west point), dLat, dLon (between points), nx, ny,
--   h = { elevation m at each point, row by row from the south-west; -99999: not known },
--   pending (still sampling; false: what's unknown has no height to be had) }
function M.want(lat, lon, radius)
  local api = rawget(_G, 'beamngEarth_api')
  if not (api and api.has and api.has('groundHeight') and api.has('transform')) then
    return { error = 'needs BeamNG.Earth 1.11 (API 1.13: groundHeight)' }
  end
  grid = gridFor(lat, lon, radius)
  idle = 0
  local h = {}
  for r = 0, grid.ny - 1 do
    for c = 0, grid.nx - 1 do
      local v = cache[key(grid, grid.i0 + r, grid.j0 + c)]
      h[#h + 1] = (type(v) == 'number' and v > NONE) and math.floor(v + 0.5) or -99999
    end
  end
  return { lat0 = grid.i0 * grid.dLat, lon0 = grid.j0 * grid.dLon, dLat = grid.dLat, dLon = grid.dLon,
    nx = grid.nx, ny = grid.ny, h = h, pending = grid.pending }
end

-- each frame: ask for up to PER_S new points a second, nearest the grid's middle first. Bounded: one pass over the
-- grid at most per frame; a whole pass with nothing to ask ends the sampling until the grid moves.
function M.update(dt)
  idle = idle + dt
  if not grid or idle > KEEP_S or not grid.pending then return end
  local api = rawget(_G, 'beamngEarth_api')
  if not (api and api.inWorld and api.inWorld()) or (api.rebasing and api.rebasing()) then return end
  allowance = math.min(PER_S, allowance + dt * PER_S)
  local order, nx = grid.order, grid.nx
  local n = #order
  for _ = 1, n do
    if allowance < 1 then break end
    if cursor > n then
      cursor = 1
      if not grid.asked then grid.pending = false; break end
      grid.asked = false
    end
    local p = order[cursor]
    cursor = cursor + 1
    local i, j = grid.i0 + math.floor(p / nx), grid.j0 + p % nx
    local kk = key(grid, i, j)
    local v = cache[kk]
    if v == nil or (type(v) == 'number' and v <= NONE) then
      grid.asked = true
      local x, y, z0 = api.toGame(i * grid.dLat, j * grid.dLon, 0)
      local gz = x and api.groundHeight(x, y)
      if v == nil then cached = cached + 1 end
      if type(gz) == 'number' and z0 then
        cache[kk] = gz - z0
      else
        allowance = allowance - 1
        v = (v or NONE + 1) - 1           -- (one more ask)
        cache[kk] = v > NONE - TRIES and v or false
      end
      if cached > MAX_CACHE then cache, cached = {}, 0 end   -- LATER: drop the farthest instead
    end
  end
end

-- for the debug page / remote.py
function M.stats() return { cached = cached, pending = grid and grid.pending, nx = grid and grid.nx, ny = grid and grid.ny } end

return M
