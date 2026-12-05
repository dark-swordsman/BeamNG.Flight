-- Nearest airports and direct-to (docs/feature-specs/airports.md, #14). Reads the flight state's lat / lon and the
-- airport database (airports.lua); gives the UI a nearest list about once a second and, with a direct-to target,
-- its bearing (initial great-circle true course), distance and ETA every frame.

local M = {}

local geo = require('beamngFlight/geo')

local NEAREST_N = 10
local NEAREST_EVERY_S = 1
local HIDDEN_BY_DEFAULT = { heliport = true }   -- kinds left out of the nearest list unless shown (dark: keep the
                                                -- data, filter in the UI)

local log = function() end
local airports
local showAll = false
local nearestIn = 0
local nearest = nil       -- the last list sent: { { ident, name, kind, dist, brg, rwyFt } } or nil
local target = nil        -- direct-to: { index, ident, name, lat, lon, elevFt }
local reason = nil        -- why there's no list ('no position: needs BeamNG.Earth', 'loading airports')

local function longestRunwayFt(a)
  local best
  for _, r in ipairs(a.runways) do
    if r.lengthFt and (not best or r.lengthFt > best) then best = r.lengthFt end
  end
  return best
end

local function filter(i) return showAll or not HIDDEN_BY_DEFAULT[airports.kind(i)] end
M.filter = filter   -- (the map hides what the nearest list hides)

local function refresh(f)
  local list = {}
  for _, n in ipairs(airports.nearest(f.lat, f.lon, NEAREST_N, filter)) do
    local a = airports.get(n.i)
    list[#list + 1] = { ident = a.ident, name = a.name, kind = a.kind, city = a.city, dist = n.dist, brg = n.brg,
      rwyFt = longestRunwayFt(a) }
  end
  nearest = list
end

-- ---- called by the core ------------------------------------------------------------------------------

function M.init(logFn, db)
  log, airports = logFn or log, db
end

-- every frame: the direct-to numbers for the flight state, and the nearest list when it's due
function M.update(dt, flight)
  local f = flight and flight.fields or {}
  if not (f.lat and f.lon) then
    reason, nearest = 'no position: needs BeamNG.Earth', nil
  elseif not airports.ready() then
    local st = airports.status()
    reason, nearest = st.state == 'loading' and 'loading airports' or ('airports: ' .. tostring(st.reason)), nil
  else
    reason = nil
    nearestIn = nearestIn - dt
    if nearestIn <= 0 then nearestIn = NEAREST_EVERY_S; refresh(f) end
  end
end

-- what the PFD and the panel show every frame (small): the direct-to target and the numbers to it
function M.ui(flight)
  if not target then return nil end
  local f = flight and flight.fields or {}
  local out = { ident = target.ident, name = target.name, elevFt = target.elevFt }
  if f.lat and f.lon then
    out.dist = geo.distance(f.lat, f.lon, target.lat, target.lon)
    out.brg = geo.bearing(f.lat, f.lon, target.lat, target.lon)
    if f.gs and f.gs > 1 then out.eta = out.dist / f.gs end
  end
  return out
end

-- the nearest list for the panel (sent about once a second while the panel is open)
function M.list()
  return { reason = reason, showAll = showAll, airports = nearest or {} }
end

-- one airport in full for the MFD's INFO page (airports.get: runways and their ends), by ident / ICAO / IATA / GPS
-- code; nil and a message when there's none
function M.info(code)
  if not airports.ready() then return nil, 'airports not loaded' end
  local i = airports.find(tostring(code or ''))
  if not i then return nil, 'no airport ' .. tostring(code) end
  local a = airports.get(i)
  a.index = nil
  return a
end

-- commands from the panel: 'dto' (arg: an ident / ICAO / IATA / GPS code), 'clear', 'showAll' (arg: true / false)
-- returns an error message for the panel, or nil
function M.command(name, arg)
  if name == 'dto' then
    local i = airports.find(tostring(arg or ''))
    if not i then return 'no airport ' .. tostring(arg) end
    local a = airports.get(i)
    target = { index = i, ident = a.ident, name = a.name, lat = a.lat, lon = a.lon, elevFt = a.elevFt }
    log('I', 'direct to ' .. a.ident .. ' (' .. a.name .. ')')
  elseif name == 'clear' then
    target = nil
  elseif name == 'showAll' then
    showAll = arg == true or arg == 'true'
    nearestIn = 0
  else
    return 'unknown command ' .. tostring(name)
  end
end

return M
