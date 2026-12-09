-- Nearest airports and the airport commands (docs/feature-specs/airports.md, #14). Reads the flight state's lat / lon
-- and the airport database (airports.lua); gives the UI a nearest list about once a second. Direct-to itself lives in
-- the navigator (nav.lua, milestone 4): 'dto' finds the airport and hands it over.

local M = {}

local geo = require('beamngFlight/geo')
local scheduler = require('beamngFlight/scheduler')

local NEAREST_N = 10
local NEAREST_EVERY_S = 1
local HIDDEN_BY_DEFAULT = { heliport = true }   -- kinds left out of the nearest list unless shown (dark: keep the
                                                -- data, filter in the UI)

local log = function() end
local airports
local showAll = false
local nearestIn = 0
local nearest = nil       -- the last list sent: { { ident, name, kind, dist, brg, rwyFt } } or nil
local nav = nil           -- the navigator (nav.lua)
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

-- the search's result (airports.nearest) made into the list for the panel; pause (optional) is called between
-- airports (reading a record parses its lines: ~0.1 ms each)
local function makeList(found, pause)
  local list = {}
  for _, n in ipairs(found or {}) do
    if pause then pause() end
    local a = airports.get(n.i)
    list[#list + 1] = { ident = a.ident, name = a.name, kind = a.kind, city = a.city, dist = n.dist, brg = n.brg,
      rwyFt = longestRunwayFt(a) }
  end
  return list
end

-- the nearest list for position f, worked out as a job of the frame scheduler (#106): the search can look at a
-- thousand airports in a dense area (~2 ms) and reading the records found takes ~1 ms more, so it's a paced job
-- (#111: spread over the second by how long the last searches took), due within NEAREST_EVERY_S (when the next one
-- starts; a newer search replaces one not done yet)
local function refresh(f)
  local la, lo = f.lat, f.lon
  scheduler.add({ id = 'nearest', name = 'nearest airports', inS = NEAREST_EVERY_S, pace = true,
    co = function()
      return makeList(airports.nearest(la, lo, NEAREST_N, filter, nil, coroutine.yield), coroutine.yield)
    end,
    onDone = function(list) nearest = list end,
    onError = function(e) log('E', 'nearest airports: ' .. tostring(e)) end })
end

-- the list from a search's result (airports.nearest), at once (tests)
function M.setNearest(found) nearest = makeList(found) end

-- ---- called by the core ------------------------------------------------------------------------------

function M.init(logFn, db, navigator)
  log, airports, nav = logFn or log, db, navigator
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

-- commands from the panel: 'dto' (arg: an ident / ICAO / IATA / GPS code), 'clear', 'showAll' (arg: true / false);
-- flight: the flight state (the present position for direct-to). Returns an error message for the panel, or nil
function M.command(name, arg, flight)
  local pos = flight and flight.fields
  if name == 'dto' then
    local i = airports.find(tostring(arg or ''))
    if not i then return 'no airport ' .. tostring(arg) end
    return nav.directTo(airports.get(i), pos)
  elseif name == 'clear' then
    nav.cancel(pos)
  elseif name == 'showAll' then
    showAll = arg == true or arg == 'true'
    nearestIn = 0
  else
    return 'unknown command ' .. tostring(name)
  end
end

return M
