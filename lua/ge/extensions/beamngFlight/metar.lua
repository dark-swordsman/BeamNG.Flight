-- The METAR store (docs/feature-specs/companion.md, #107): the real weather reports of the stations around the plane,
-- as the companion add-on fetched them from aviationweather.gov. Read by the ATIS (#61).
--
-- How it works, in plain words:
-- - The companion sends every report in a box around the plane (about 90 NM each way) each time it fetches: every
--   5 minutes, and soon after the plane has moved 30 NM or teleported. Each message replaces the whole store, so a
--   station that left the box is gone too.
-- - A report is the protocol's tidy form (the spec's table): id, place, observation time (real UTC: METARs are the
--   real world's weather, now), wind, visibility, weather, clouds, temperature, dew point, altimeter.
-- - A failed fetch keeps the last reports and says why (status 'error'); no companion is 'inactive' with its reason.

local M = {}

local MAX_REPORTS = 2000       -- more than this in one message is cut (the API gives 400 at most a query)

local log = function() end
local companion = nil
local reports = {}             -- id -> report
local count = 0
local box, fetched = nil, nil  -- [s, w, n, e] and when (unix s, real time) of the last good message
local fetchErr = nil

local function onMetar(msg)
  if msg.error then
    if msg.error ~= fetchErr then log('W', 'metar: ' .. tostring(msg.error)) end
    fetchErr = tostring(msg.error)
    return
  end
  local list = type(msg.reports) == 'table' and msg.reports or {}
  local new, n = {}, 0
  for i = 1, math.min(#list, MAX_REPORTS) do
    local r = list[i]
    if type(r) == 'table' and type(r.id) == 'string' then new[r.id] = r; n = n + 1 end
  end
  reports, count, fetchErr = new, n, nil
  box = type(msg.box) == 'table' and msg.box or nil
  fetched = tonumber(msg.fetched)
  log('I', string.format('metar: %d reports around the plane', n))
end

-- ---- API ---------------------------------------------------------------------------------------------

function M.init(logFn, companionMod)
  log, companion = logFn or log, companionMod
  companion.on('metar', onMetar)
end

-- the report of station id (ICAO, e.g. 'KLAX'), or nil
function M.get(id) return reports[id] end

-- every report: id -> report (read only)
function M.all() return reports end

-- the reports within maxNm of lat / lon, nearest first: { { report, nm }, ... }
function M.near(lat, lon, maxNm)
  local geo = require('beamngFlight/geo')
  local out = {}
  for _, r in pairs(reports) do
    if r.lat and r.lon then
      local nm = geo.distance(lat, lon, r.lat, r.lon) / 1852
      if nm <= maxNm then out[#out + 1] = { report = r, nm = nm } end
    end
  end
  table.sort(out, function(a, b) return a.nm < b.nm end)
  return out
end

function M.status()
  local cs = companion and companion.status()
  if fetchErr then return { state = 'error', reason = fetchErr } end
  if cs and cs.state ~= 'ok' then return cs end
  if not fetched then return { state = 'inactive', reason = 'no reports yet' } end
  return { state = 'ok' }
end

-- for the flight state (the debug page): a summary, and the station ids
function M.ui()
  local ids = {}
  for id in pairs(reports) do ids[#ids + 1] = id end
  table.sort(ids)
  local st = M.status()
  return { state = st.state, reason = st.reason, count = count, box = box,
    ageS = fetched and (os.time() - fetched) or nil, ids = ids }
end

return M
