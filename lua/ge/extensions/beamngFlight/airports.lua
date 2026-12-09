-- Airports, their runways and radio frequencies from OurAirports (docs/feature-specs/airports.md). Loads
-- data/airports.tsv, built by tools/build_airports.py (its docstring has the format), as a job of the frame scheduler
-- (#111; scheduler.lua): parsing it all at once froze the game for ~0.4 s (docs/QUIRKS.md), so it pauses every
-- PARSE_YIELD_LINES lines and takes ~1.5 s of frames at the scheduler's budget.
-- LATER: one slice in most loads still takes ~15 ms (the rest ~0.1 ms), at a different place each time: likely the
-- game's Lua heap (a garbage-collector step or the interned-string table growing, both over all of GE Lua's memory),
-- which slicing can't reach; fewer strings made while loading would make it rarer (#111) Keeps only what lookups need per airport (ident, type,
-- lat / lon, where its lines are); the rest of a record is read from the file text when asked for (get).
-- Record types it doesn't know are skipped, so the builder can add new ones: the navaids' N lines (#20) are in the
-- file already and not read yet.

local M = {}

local geo = require('beamngFlight/geo')
local scheduler = require('beamngFlight/scheduler')

local FILE = '/lua/ge/extensions/beamngFlight/data/airports.tsv'
local FORMAT_VERSION = '2'
local PARSE_YIELD_LINES = 256   -- lines between pauses while loading (~0.1 ms of parsing)
local LOAD_DUE_S = 5        -- the load's deadline: everything airport waits on it, but no frame should stutter for it
local CELL = 1              -- grid cell size, degrees of lat and lon

local log = function() end
local status = { state = 'inactive', reason = 'not loaded' }
local text, pos             -- the file, and where parsing is
local n = 0
local ident, kind, lat, lon, lineAt = {}, {}, {}, {}, {}
local kidsFrom, kidsTo = {}, {}  -- byte span of an airport's own lines (runways, frequencies) after its A line
local nf, fqAirport, fqType, fqKhz = 0, {}, {}, {}   -- every frequency line: its airport, type, kHz (the radio's stations, #97)
local codes = {}            -- upper-case ident / ICAO / IATA / GPS code -> airport index (first one wins)
local grid = {}             -- cell key -> list of airport indices
local t0

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'airports: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

local function cellKey(la, lo) return math.floor(la / CELL) * 1000 + math.floor(lo / CELL) end

local function addCode(c, i)
  if c ~= '' then
    c = c:upper()
    if not codes[c] then codes[c] = i end
  end
end

-- parse the whole file, calling yield every PARSE_YIELD_LINES lines (the scheduler's coroutine.yield)
local function parse(yield)
  local len = #text
  local count = 0
  while pos <= len do
    local e = text:find('\n', pos, true) or len + 1
    local c = text:byte(pos)
    if c == 65 then   -- 'A'
      local id, ty, la, lo, icao, iata, gps =
        text:match('^A\t([^\t]*)\t([^\t]*)\t[^\t]*\t([^\t]*)\t([^\t]*)\t[^\t]*\t([^\t]*)\t([^\t]*)\t([^\t]*)', pos)
      la, lo = tonumber(la), tonumber(lo)
      if id and la and lo then
        n = n + 1
        ident[n], kind[n], lat[n], lon[n], lineAt[n] = id, ty, la, lo, pos
        local k = cellKey(la, lo)
        local cell = grid[k]
        if not cell then cell = {}; grid[k] = cell end
        cell[#cell + 1] = n
        addCode(id, n); addCode(icao, n); addCode(iata, n); addCode(gps, n)
      end
    elseif (c == 82 or c == 70) and n > 0 then   -- 'R' (runway) or 'F' (frequency): belongs to airport n
      if not kidsFrom[n] then kidsFrom[n] = pos end
      kidsTo[n] = e - 1
      if c == 70 then
        local ty, khz = text:match('^F\t([^\t]*)\t([^\t\n]*)', pos)
        khz = tonumber(khz)
        if khz then
          nf = nf + 1
          fqAirport[nf], fqType[nf], fqKhz[nf] = n, ty, math.floor(khz)
        end
      end
    end
    pos = e + 1
    count = count + 1
    if count % PARSE_YIELD_LINES == 0 then yield(pos / len) end   -- (the share done: paces the job)
  end
end

-- ---- API ---------------------------------------------------------------------------------------------

function M.init(logFn)
  log = logFn or log
  local ok, s = pcall(readFile, FILE)
  if not ok or type(s) ~= 'string' then
    setStatus('error', 'no ' .. FILE .. ': run tools/build_airports.py')
    return
  end
  local ver, built, nAp, nRw, nFq = s:match('^#beamngFlight%-airports\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t\n]*)\t?([^\t\n]*)')
  if ver ~= FORMAT_VERSION then
    setStatus('error', 'airports.tsv has format ' .. tostring(ver) .. ', expected ' .. FORMAT_VERSION ..
      ': run tools/build_airports.py')
    return
  end
  log('I', string.format('airports: loading %s airports, %s runways, %s frequencies (data built %s)', nAp, nRw, nFq,
    built))
  text, pos, t0 = s, (s:find('\n', 1, true) or #s) + 1, os.clock()
  -- the tables made at their full size from the header's counts: growing them as they fill rehashes them whole,
  -- several ms in one slice at each doubling (#111)
  local okNew, tnew = pcall(require, 'table.new')   -- (LuaJIT's; plain tables if it's missing)
  if okNew then
    local na, nq = tonumber(nAp) or 0, tonumber(nFq) or 0
    ident, kind, lat, lon, lineAt = tnew(na, 0), tnew(na, 0), tnew(na, 0), tnew(na, 0), tnew(na, 0)
    kidsFrom, kidsTo = tnew(na, 0), tnew(na, 0)
    fqAirport, fqType, fqKhz = tnew(nq, 0), tnew(nq, 0), tnew(nq, 0)
    codes = tnew(0, na * 2)
  end
  setStatus('loading', nil)
  local ok, why = scheduler.add({ id = 'airports', name = 'airport loader', inS = LOAD_DUE_S, pace = true,
    co = function() parse(coroutine.yield) end,
    onDone = function()
      setStatus('ok', nil)
      log('I', string.format('airports: %d loaded in %.1f s of frames', n, os.clock() - t0))
    end,
    onError = function(e)
      setStatus('error', 'parse failed near byte ' .. tostring(pos) .. ': ' .. tostring(e))
      text = nil
    end })
  if not ok then setStatus('error', 'loading: ' .. tostring(why)) end
end

-- { state = 'loading' | 'ok' | 'error' | 'inactive', reason, count }: for the UI and the log
function M.status()
  return { state = status.state, reason = status.reason, count = n }
end

function M.ready() return status.state == 'ok' end

-- the airport with this ident, ICAO, IATA or GPS code (any case); its index or nil
function M.find(code)
  if not M.ready() or type(code) ~= 'string' then return nil end
  return codes[code:upper()]
end

-- the k nearest airports to lat / lon, nearest first: { { i, dist (m), brg (deg true) }, ... }.
-- filter(i) -> false leaves an airport out (e.g. by kind). Grows a search box of grid cells around the point: after
-- step r it holds every airport within r cells of latitude (r * ~111 km), because its longitude span widens with
-- latitude to cover that distance (the whole circle near a pole). Stops once the k-th airport found is that close,
-- or at maxDeg degrees out. pause, when given, is called every PAUSE_EVERY airports looked at: a job on the frame
-- scheduler passes coroutine.yield, so a search over a dense area is spread over frames (#106).
local PAUSE_EVERY = 64
local LON_CELLS = 360 / CELL
local LAT_M = geo.R * math.rad(CELL)
function M.nearest(la, lo, k, filter, maxDeg, pause)
  if not M.ready() then return {} end
  k, maxDeg = k or 10, maxDeg or 10
  local found, seen, looked = {}, {}, 0
  local ci, cj = math.floor(la / CELL), math.floor(lo / CELL)
  for r = 0, maxDeg / CELL do
    -- the most poleward latitude in the box sets how many longitude cells r * LAT_M spans
    local poleward = math.max(math.abs((ci - r) * CELL), math.abs((ci + r + 1) * CELL))
    local c = poleward >= 90 and 0 or math.cos(math.rad(poleward))
    local dj = c * LON_CELLS / 2 > r + 1 and math.ceil((r + 1) / c) or LON_CELLS / 2
    for i = ci - r, ci + r do
      for j = cj - dj, cj + dj do
        local jj = (j + LON_CELLS / 2) % LON_CELLS - LON_CELLS / 2   -- (wrap across the antimeridian)
        local key = i * 1000 + jj
        if not seen[key] then
          seen[key] = true
          local cell = grid[key]
          if cell then
            for _, a in ipairs(cell) do
              if not filter or filter(a) ~= false then
                found[#found + 1] = { i = a, dist = geo.distance(la, lo, lat[a], lon[a]) }
              end
              looked = looked + 1
              if pause and looked % PAUSE_EVERY == 0 then pause() end
            end
          end
        end
      end
    end
    if #found >= k then
      table.sort(found, function(x, y) return x.dist < y.dist end)
      if found[k].dist <= r * LAT_M then break end
    end
  end
  table.sort(found, function(x, y) return x.dist < y.dist end)
  for i = #found, k + 1, -1 do found[i] = nil end
  for _, f in ipairs(found) do f.brg = geo.bearing(la, lo, lat[f.i], lon[f.i]) end
  return found
end

-- every airport within radius m of lat / lon (filter(i) -> false leaves one out): { { i, dist }, ... }, unsorted
function M.within(la, lo, radius, filter)
  if not M.ready() then return {} end
  local dLat = radius / LAT_M * CELL
  local c = math.cos(math.rad(math.min(89, math.abs(la) + dLat)))
  local dLon = c > 0.01 and dLat / c or 180
  local out = {}
  for i = math.floor((la - dLat) / CELL), math.floor((la + dLat) / CELL) do
    local seen = {}
    for j = math.floor((lo - dLon) / CELL), math.floor((lo + dLon) / CELL) do
      local jj = (j + LON_CELLS / 2) % LON_CELLS - LON_CELLS / 2   -- (wrap across the antimeridian)
      if not seen[jj] then
        seen[jj] = true
        local cell = grid[i * 1000 + jj]
        if cell then
          for _, a in ipairs(cell) do
            if not filter or filter(a) ~= false then
              local d = geo.distance(la, lo, lat[a], lon[a])
              if d <= radius then out[#out + 1] = { i = a, dist = d } end
            end
          end
        end
      end
    end
  end
  return out
end

local function str(s) return s ~= '' and s or nil end
local function numOrNil(s) return tonumber(s) end

-- airport i in full: { ident, kind, name, lat, lon, elevFt, icao, iata, gps, country, city, runways = { ... },
-- freqs = { ... } }
-- runway: { lengthFt, widthFt, surface, lighted, ends = { { ident, lat, lon, elevFt, hdg, displacedFt }, x2 } }
-- (ends without coordinates have lat / lon nil: most small airports')
-- frequency: { type ('TWR', 'ATIS', 'CTAF', ...: OurAirports' own words, upper case), khz (integer: 118075 for
-- 118.075 MHz), name (its description, may be nil) }, in the data's order
function M.get(i)
  if not (text and ident[i]) then return nil end
  local e = text:find('\n', lineAt[i], true) or #text + 1
  local f = {}
  for v in (text:sub(lineAt[i], e - 1) .. '\t'):gmatch('([^\t]*)\t') do f[#f + 1] = v end
  local a = { index = i, ident = f[2], kind = f[3], name = f[4], lat = tonumber(f[5]), lon = tonumber(f[6]),
    elevFt = numOrNil(f[7]), icao = str(f[8]), iata = str(f[9]), gps = str(f[10]), country = str(f[11]),
    city = str(f[12]), runways = {}, freqs = {} }
  if kidsFrom[i] then
    for line in text:sub(kidsFrom[i], kidsTo[i]):gmatch('[^\n]+') do
      local r = {}
      for v in (line .. '\t'):gmatch('([^\t]*)\t') do r[#r + 1] = v end
      local function rwEnd(o)
        return { ident = str(r[o]), lat = numOrNil(r[o + 1]), lon = numOrNil(r[o + 2]), elevFt = numOrNil(r[o + 3]),
          hdg = numOrNil(r[o + 4]), displacedFt = numOrNil(r[o + 5]) }
      end
      if r[1] == 'R' then
        a.runways[#a.runways + 1] = { lengthFt = numOrNil(r[2]), widthFt = numOrNil(r[3]), surface = str(r[4]),
          lighted = r[5] == '1', ends = { rwEnd(6), rwEnd(12) } }
      elseif r[1] == 'F' and tonumber(r[3]) then
        a.freqs[#a.freqs + 1] = { type = r[2], khz = math.floor(tonumber(r[3])), name = str(r[4]) }
      end   -- (other record types: skipped)
    end
  end
  return a
end

-- every frequency in the data (~30k), for the radio's stations (radio.lua): three lists of the same length, the
-- airport index, OurAirports' type ('ATIS', 'TWR', ...) and kHz (integer). Read only; empty until loaded.
function M.freqs() return fqAirport, fqType, fqKhz end

-- cheap per-airport reads (no record parse)
function M.ident(i) return ident[i] end
function M.kind(i) return kind[i] end
function M.latLon(i) return lat[i], lon[i] end
function M.count() return n end

return M
