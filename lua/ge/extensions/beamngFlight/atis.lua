-- ATIS and automated weather broadcasts (#61, docs/feature-specs/atis.md): writes each weather station's message
-- from the airport's real METAR (metar.lua, fetched by the companion) as plain sentences, and registers them with the
-- speech engine (speech.lua). The radio (radio.lua) asks for a station's message when the station is heard.
--
-- How a message is built, in plain words (US automated style: docs/references/radios.md, ASOS User's Guide 6.5):
-- - ATIS (an airport's terminal information service): "<airport> information <letter>." / "<time> zulu." / wind /
--   visibility / weather / sky / temperature and dew point / altimeter / "Landing and departing runway <n>." /
--   "Advise on initial contact you have information <letter>." One sentence per item: the speech engine says each
--   with its own rise and fall, and the radio puts a pause between them.
-- - AWOS / ASOS (automated weather stations at smaller fields): "<airport> automated weather observation." / time /
--   the same weather items; no letter, runway or closing.
-- - The information letter goes A to Z and round again, one step for each new report (a real ATIS gets a new letter
--   each time it's recorded). The first letter a station has comes from its report's hour, so it isn't always A.
-- - Wind: the METAR gives it in true degrees; broadcasts speak magnetic (magvar.lua, the World Magnetic Model),
--   rounded to 10 degrees, digit by digit ("three six zero" for north). Under 1 knot is "calm"; "variable" when the
--   report has no direction; gusts and a direction varying between two values are said after it.
-- - Altimeter: in inches of mercury where the report gives it that way (A2992 in the raw METAR: North America and a
--   few others), else as QNH in hectopascals ("Q N H one zero one three"), as the report gives it.
-- - A missing element is said as "missing", as automated stations do. A station whose airport has no report says
--   "<airport> weather not available." on its loop, so the pilot knows the frequency is right (dark, 2026-12-09).
-- - Runway in use (ATIS only): the runway end most into the wind (the largest headwind part), and its parallels;
--   with a light or variable wind (under 5 knots) the longest runway. Airports choose their own runway in reality
--   (noise rules, calm-wind runways), and nothing in our data says which: this is the common default.
-- - The airport's name is said when every word of it is in the speech table; otherwise its code in the phonetic
--   alphabet (dark, 2026-12-09: "say the ICAO code instead").
--
-- LATER: ICAO-style wording outside North America (visibility in metres or kilometres, CAVOK, the letter at the end)
-- when we start flying elsewhere (dark, 2026-12-09: US style plus QNH for now).
-- LATER: real runway in use, approaches and notices (D-ATIS text where it exists, through the companion) instead of
-- picking a runway from the wind.

local M = {}

local magvar = require('beamngFlight/magvar')
local text = require('beamngFlight/speechtext')

local GAP_S = 0.6              -- silence between items (dark, 2026-12-09, by ear; docs/feature-specs/atis.md)
local END_S = 3                -- silence after the last item, before the message starts again (dark, 2026-12-09)
local LIGHT_KT = 5             -- wind under this: the longest runway, not the one into the wind
local MAX_KEPT = 16            -- stations whose message is kept; the least recently asked for is dropped

local log = function() end
local airports, metar, speech
-- station id -> { reportTime, letter, msg, asked (os.clock) }
local kept, nKept = {}, 0
-- (each load of this module names its items anew, so the UI asks for fresh sound after a reload)
local GEN = string.format('%x', math.floor(os.clock() * 1000) % 0x100000)

local DIGITS = { [0] = 'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'niner' }
local LETTERS = { 'alpha', 'bravo', 'charlie', 'delta', 'echo', 'foxtrot', 'golf', 'hotel', 'india', 'juliett',
  'kilo', 'lima', 'mike', 'november', 'oscar', 'papa', 'quebec', 'romeo', 'sierra', 'tango', 'uniform', 'victor',
  'whiskey', 'xray', 'yankee', 'zulu' }

-- "250" -> "two five zero"; numbers said digit by digit, with at least `width` digits
local function digits(n, width)
  local s = string.format('%0' .. (width or 1) .. 'd', math.floor(n + 0.5))
  local out = {}
  for c in s:gmatch('%d') do out[#out + 1] = DIGITS[tonumber(c)] end
  return table.concat(out, ' ')
end

-- a code spelled in the phonetic alphabet, digits as digits: "KLAX" -> "kilo lima alpha xray"
local function spell(code)
  local out = {}
  for c in tostring(code):upper():gmatch('[%w]') do
    local d = tonumber(c)
    out[#out + 1] = d and DIGITS[d] or LETTERS[c:byte() - 64]
  end
  return table.concat(out, ' ')
end

-- a height in feet as said on the radio: 2500 "two thousand five hundred", 12000 "one two thousand", 800 "eight
-- hundred"
local function height(ft)
  ft = math.floor(ft / 100 + 0.5) * 100
  if ft <= 0 then return 'zero' end
  local th, hu = math.floor(ft / 1000), math.floor(ft % 1000 / 100)
  local out = {}
  if th > 0 then out[#out + 1] = digits(th) .. ' thousand' end
  if hu > 0 then out[#out + 1] = DIGITS[hu] .. ' hundred' end
  return table.concat(out, ' ')
end

-- a runway's name: "24R" -> "two four right"; the leading zero dropped, as US controllers say it ("runway six")
local SIDES = { L = 'left', R = 'right', C = 'center' }
local function runwayName(ident)
  local num, side = tostring(ident):match('^0*(%d+)([LRC]?)$')
  if not num then return nil end
  return digits(tonumber(num)) .. (SIDES[side] and (' ' .. SIDES[side]) or '')
end

-- a magnetic direction from a true one, rounded to 10, "three six zero" for north
local function magDir(trueDeg, lat, lon, year)
  local d = math.floor(magvar.toMagnetic(trueDeg, lat, lon, year) / 10 + 0.5) * 10
  if d <= 0 then d = 360 end
  return digits(d, 3)
end

local function windItem(r, lat, lon, year)
  if not r.windKt then return 'Wind missing.' end
  local kt = math.floor(r.windKt + 0.5)
  if kt < 1 then return 'Wind calm.' end
  local s
  if r.windVrb or not r.windDir then s = 'Wind variable at ' .. digits(kt)
  else s = 'Wind ' .. magDir(r.windDir, lat, lon, year) .. ' at ' .. digits(kt) end
  if r.gustKt then s = s .. ', gusts ' .. digits(r.gustKt) end
  if r.windFrom and r.windTo then
    s = s .. ', variable between ' .. magDir(r.windFrom, lat, lon, year) .. ' and ' .. magDir(r.windTo, lat, lon, year)
  end
  return s .. '.'
end

-- statute miles as said: whole miles, or quarters below 3 ("one and one half", "three quarters")
local QUARTERS = { [1] = 'one quarter', [2] = 'one half', [3] = 'three quarters' }
local function visItem(r)
  if r.cavok then return 'Ceiling and visibility okay.' end
  local v = r.visSm
  if not v then return 'Visibility missing.' end
  if v >= 3 then return 'Visibility ' .. digits(math.min(math.floor(v + 0.001), 10)) .. '.' end
  local q = math.floor(v * 4 + 0.5)
  if q < 1 then return 'Visibility less than one quarter.' end
  local whole, part = math.floor(q / 4), q % 4
  local s = whole > 0 and digits(whole) or ''
  if part > 0 then s = s .. (whole > 0 and ' and ' or '') .. QUARTERS[part] end
  return 'Visibility ' .. s .. '.'
end

-- present weather, METAR codes to words (WMO / FAA codes; docs/references/radios.md)
local PHENOMENA = { DZ = 'drizzle', RA = 'rain', SN = 'snow', SG = 'snow grains', IC = 'ice crystals',
  PL = 'ice pellets', GR = 'hail', GS = 'small hail', UP = 'unknown precipitation', BR = 'mist', FG = 'fog',
  FU = 'smoke', VA = 'volcanic ash', DU = 'dust', SA = 'sand', HZ = 'haze', PY = 'spray', PO = 'dust whirls',
  SQ = 'squalls', FC = 'funnel cloud', SS = 'sandstorm', DS = 'duststorm' }
local DESCRIPTORS = { MI = 'shallow', PR = 'partial', BC = 'patches', DR = 'drifting', BL = 'blowing',
  FZ = 'freezing', TS = 'thunderstorm' }
local function wxGroup(g)
  local out = {}
  local intensity, vicinity = '', false
  if g:sub(1, 1) == '-' then intensity, g = 'light', g:sub(2)
  elseif g:sub(1, 1) == '+' then intensity, g = 'heavy', g:sub(2) end
  if g:sub(1, 2) == 'VC' then vicinity, g = true, g:sub(3) end
  if g == '+FC' or (intensity == 'heavy' and g == 'FC') then return 'tornado' end
  local desc, showers, phen = {}, false, {}
  for i = 1, math.min(#g, 16), 2 do   -- (codes come in pairs; bounded by the cap)
    local c = g:sub(i, i + 1)
    if c == 'SH' then showers = true
    elseif DESCRIPTORS[c] then desc[#desc + 1] = DESCRIPTORS[c]
    elseif PHENOMENA[c] then phen[#phen + 1] = PHENOMENA[c]
    else return nil end   -- (not a weather code: left out)
  end
  if intensity ~= '' then out[#out + 1] = intensity end
  for _, d in ipairs(desc) do out[#out + 1] = d end
  for _, p in ipairs(phen) do out[#out + 1] = p end
  if showers then out[#out + 1] = 'showers' end
  if #out == 0 or (#out == 1 and intensity ~= '') then return nil end
  if vicinity then out[#out + 1] = 'in vicinity' end
  return table.concat(out, ' ')
end
local function wxItem(r)
  if type(r.wx) ~= 'string' or r.wx == '' then return nil end
  local parts = {}
  for g in r.wx:gmatch('%S+') do
    local w = wxGroup(g)
    if w then parts[#parts + 1] = w end
    if #parts >= 4 then break end
  end
  if #parts == 0 then return nil end
  local s = table.concat(parts, ', ')
  return s:sub(1, 1):upper() .. s:sub(2) .. '.'
end

-- sky: layers lowest first; the first broken or overcast layer is the ceiling ("ceiling one two thousand broken")
local COVERS = { FEW = 'few clouds', SCT = 'scattered clouds', BKN = 'broken', OVC = 'overcast' }
local function skyItem(r)
  if r.cavok then return nil end
  local layers = type(r.clouds) == 'table' and r.clouds or {}
  if #layers == 0 then return 'Sky clear.' end
  local parts, ceiling = {}, false
  for i = 1, math.min(#layers, 6) do
    local l = layers[i]
    local cover, base = tostring(l.cover), tonumber(l.baseFt)
    if cover == 'OVX' then
      parts[#parts + 1] = 'sky obscured, vertical visibility ' .. (base and height(base) or 'missing')
      ceiling = true
    elseif COVERS[cover] and base then
      if cover == 'FEW' or cover == 'SCT' then
        parts[#parts + 1] = COVERS[cover] .. ' at ' .. height(base)
      else
        parts[#parts + 1] = (ceiling and '' or 'ceiling ') .. height(base) .. ' ' .. COVERS[cover]
        ceiling = true
      end
    end
  end
  if #parts == 0 then return 'Sky clear.' end
  local s = table.concat(parts, ', ') .. '.'
  if s:sub(1, 3) == 'sky' then return 'S' .. s:sub(2) end   -- ("Sky obscured, ...": not "sky condition, sky ...")
  return 'Sky condition, ' .. s
end

local function tempWords(c)
  if not c then return 'missing' end
  c = math.floor(c + 0.5)
  return (c < 0 and 'minus ' or '') .. digits(math.abs(c), 2)
end
local function tempItem(r)
  return 'Temperature ' .. tempWords(r.tempC) .. ', dew point ' .. tempWords(r.dewC) .. '.'
end

local function altimItem(r)
  local hpa = tonumber(r.altimHpa)
  local raw = type(r.raw) == 'string' and r.raw or ''
  local a = raw:match(' A(%d%d%d%d)[%s=]') or raw:match(' A(%d%d%d%d)$')
  local q = raw:match(' Q(%d%d%d%d?)[%s=]') or raw:match(' Q(%d%d%d%d?)$')
  if a then return 'Altimeter ' .. digits(tonumber(a), 4) .. '.' end
  if q then return 'Q N H ' .. digits(tonumber(q)) .. '.' end
  if not hpa then return 'Altimeter missing.' end
  return 'Altimeter ' .. digits(hpa * 0.0295300 * 100, 4) .. '.'
end

-- the runway in use: the end most into the wind and the parallel ends within 15 degrees of it; with a light wind the
-- longest runway's first end. Text, or nil when the airport has no runway ends with a heading.
local function runwayItem(a, r)
  local ends = {}
  for _, rw in ipairs(a and a.runways or {}) do
    for _, e in ipairs(rw.ends or {}) do
      if e.ident and runwayName(e.ident) and e.hdg then ends[#ends + 1] = { e = e, len = rw.lengthFt or 0 } end
    end
  end
  if #ends == 0 then return nil end
  local best
  local into = r.windDir and not r.windVrb and (r.windKt or 0) >= LIGHT_KT
  for _, x in ipairs(ends) do
    x.head = into and math.cos(math.rad(r.windDir - x.e.hdg)) or 0
    if not best or x.head > best.head + 0.01 or (math.abs(x.head - best.head) <= 0.01 and x.len > best.len) then
      best = x
    end
  end
  local names = {}
  for _, x in ipairs(ends) do
    local dh = math.abs((x.e.hdg - best.e.hdg + 180) % 360 - 180)
    if dh <= 15 then names[#names + 1] = runwayName(x.e.ident) end
  end
  local last = table.remove(names)
  local list = #names > 0 and (table.concat(names, ', ') .. ' and ' .. last) or last
  return 'Landing and departing runway' .. (#names > 0 and 's ' or ' ') .. list .. '.'
end

local function zulu(t)
  return digits(tonumber(os.date('!%H%M', t)), 4) .. ' zulu'
end

-- the airport's name if it can be said, else its code spelled
local function sayName(a, st)
  local name = a and a.name
  if name then
    name = name:gsub('[^%w%s\'-]', ' '):gsub('%-', ' ')
    if text.canSay(name) then return name end
  end
  return spell(st.ident)
end

-- the report for a station's airport: by its ident, else its ICAO or GPS code (OurAirports' ident is a local code
-- for some airports)
local function reportFor(st)
  if st.codes == nil then   -- (looked up once per station: the full record is parsed from text)
    local a = airports.get(st.airport)
    st.codes = { a and a.icao, a and a.gps }
  end
  return metar.get(st.ident) or (st.codes[1] and metar.get(st.codes[1])) or (st.codes[2] and metar.get(st.codes[2]))
end

local function sentences(st, a, r, letter)
  local list = {}
  local name = sayName(a, st)
  if not r then
    list[1] = name .. ' weather not available.'
    return list
  end
  local lat, lon = r.lat or st.lat, r.lon or st.lon
  local year = magvar.year(tonumber(r.time))
  local atis = st.kind == 'atis'
  if atis then
    list[#list + 1] = name .. ' information ' .. LETTERS[letter] .. '.'
  else
    list[#list + 1] = name .. ' automated weather observation.'
  end
  list[#list + 1] = (r.time and zulu(r.time) or 'Time missing') .. '.'
  list[#list + 1] = windItem(r, lat, lon, year)
  list[#list + 1] = visItem(r)
  list[#list + 1] = wxItem(r)
  list[#list + 1] = skyItem(r)
  list[#list + 1] = tempItem(r)
  list[#list + 1] = altimItem(r)
  if atis then
    list[#list + 1] = runwayItem(a, r)
    list[#list + 1] = 'Advise on initial contact you have information ' .. LETTERS[letter] .. '.'
  end
  local out = {}
  for i = 1, 12 do if list[i] then out[#out + 1] = list[i] end end   -- (items left out are nil: closed up)
  return out
end

local function drop(id)
  local k = kept[id]
  if not k then return end
  if k.msg then for _, it in ipairs(k.msg.items) do speech.forget(it.key) end end
  kept[id], nKept = nil, nKept - 1
end

-- ---- API ---------------------------------------------------------------------------------------------

function M.init(logFn, airportsMod, metarMod, speechMod)
  log, airports, metar, speech = logFn or log, airportsMod, metarMod, speechMod
end

-- The message of station st (radio.lua's station: id, kind, airport, ident, lat, lon), built when its report changes:
-- { id, items = { { key, durS, text } }, gapS (between items), endS (after the last, before it starts again) }; id
-- changes with each new message.
function M.message(st)
  local r = metar and reportFor(st)
  local rt = r and tonumber(r.time) or 0
  local k = kept[st.id]
  if k and k.reportTime == rt and k.msg then
    k.asked = os.clock()
    return k.msg
  end
  -- the letter: one on from the last report's, or from the report's hour for a station new to us
  local letter
  if k and k.letter then letter = k.letter % 26 + 1
  else
    local h = 0
    for c = 1, #st.id do h = (h * 31 + st.id:byte(c)) % 1000003 end
    letter = (math.floor(rt / 3600) + h) % 26 + 1
  end
  drop(st.id)
  if nKept >= MAX_KEPT then   -- (the least recently asked for goes; bounded: one pass over at most MAX_KEPT)
    local old, oldT = nil, math.huge
    for id, x in pairs(kept) do if x.asked < oldT then old, oldT = id, x.asked end end
    if old then drop(old) end
  end
  local list = sentences(st, airports.get(st.airport), r, letter)
  local items = {}
  local mid = st.id .. '@' .. rt .. '@' .. GEN
  for i, s in ipairs(list) do
    local input, why = text.compose(s)
    if not input then
      local w = type(why) == 'table' and ('no pronunciation for ' .. table.concat(why, ', ')) or tostring(why)
      log('W', 'atis: ' .. st.id .. ': "' .. s .. '" left out (' .. w .. ')')
    else
      local key = 'atis:' .. mid .. ':' .. i
      items[#items + 1] = { key = key, durS = speech.register(key, input), text = s }
    end
  end
  local msg = { id = mid, items = items, gapS = GAP_S, endS = END_S }
  kept[st.id] = { reportTime = rt, letter = r and letter or (k and k.letter), msg = msg, asked = os.clock() }
  nKept = nKept + 1
  log('I', 'atis: ' .. st.id .. ': ' .. table.concat(list, ' '))
  return msg
end

-- the time of station st's report (0 for none), cheap: when it changes, the message does (the radio tells the UI)
function M.reportTime(st)
  local r = metar and reportFor(st)
  return r and tonumber(r.time) or 0
end

-- tests: the sentences station st would say now, without making sound
function M.preview(st)
  return sentences(st, airports.get(st.airport), metar and reportFor(st), 1)
end

M._test = { digits = digits, height = height, runwayName = runwayName, wxGroup = wxGroup, visItem = visItem,
  skyItem = skyItem, altimItem = altimItem, windItem = windItem, spell = spell }

return M
