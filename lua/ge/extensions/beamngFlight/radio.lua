-- The radio system's core (docs/feature-specs/radio.md, #97): stations, reception, receivers and the audio panel.
-- The sound itself is made in the UI (ui/modules/apps/BeamNGFlight/radio/radio.js); this side decides what each
-- receiver hears and how well, and tells the UI when that changes ('BeamNGFlightRadio', sent by core.lua).
--
-- How it works, in plain words:
-- - Stations transmit on a frequency from a place. For now: every airport's weather broadcast in our data (ATIS,
--   AWOS, ASOS: OurAirports' frequency types, KINDS below), each a looping text message. Real ATIS is a continuous
--   broadcast, so tuning in starts mid-message: each station's place in its message follows a game-time clock with
--   its own offset (ageS).
-- - A COM receiver (one generic type, as many as the plane has; one for now) has an active and a standby frequency
--   (kHz integers, 118000-136990), a volume and a squelch override, like a typical panel COM (docs/references/
--   radios.md). You tune standby and swap it in. It's kept in /settings/beamngFlight/radio.json, as a real radio
--   keeps its frequencies through a power cycle.
-- - Reception, 4 times a second and at once after a change: for the active frequency, every station on it: its
--   distance, the radio horizon (line of sight, 1.23 x (sqrt(h plane) + sqrt(h antenna)) NM, heights in ft above the
--   station's airport) and its service volume (range, ceiling above ground; AIM 4-1-13 for ATIS, 7-1-10 for AWOS /
--   ASOS). Signal 0-1: full inside 70% of the reach (and of the ceiling), falling to 0 at the edge. The strongest
--   station wins (real AM radios would garble two at once). No terrain shadowing yet.
-- - Audio panel: which receivers the pilot hears and where the mic goes. Fixed to COM 1 for now.
-- - Push to talk (a held key, 'ptt' command): transmits on the mic's COM. As on a real radio, that COM hears nothing
--   while it transmits. What goes out: that we transmit, on which frequency (M.netState), and our voice, which the
--   companion sends (net.lua, #155).
-- - Other players on the flight network (net.lua) are stations too, while they transmit: on their frequency, at
--   their place, their antenna at their height above the ground. Their reach is the radio horizon between the two
--   planes alone (no service volume): air-to-air VHF reaches as far as the line of sight.
-- - Volume: the game's master volume x its Intercom slider (the co-driver voice channel, the nearest thing to a
--   headset) x our trim (dB, setting radioTrimDb), 0 while the game is paused: the UI's sound is outside the game's
--   mixer (docs/QUIRKS.md), so it follows the game's sliders by hand.
-- - Off (the MFD's SYS page, DEBUG: Radio OFF, setting radioOff): no reception is worked out and every receiver hears
--   nothing, so the UI stops its sound and asks for no speech; master volume 0 silences the squelch hiss too. The
--   frequencies and volumes are kept. For testing (e.g. timing the frame without the radio, #106).

local M = {}

local geo = require('beamngFlight/geo')
local scheduler = require('beamngFlight/scheduler')

local SAVE_FILE = '/settings/beamngFlight/radio.json'
local RX_EVERY_S = 0.25        -- reception rate (spec: 4 Hz; faster changes nothing audible)
local VOLUME_EVERY_S = 1       -- how often the game's volume sliders are read
local RESEND_S = 5             -- the whole radio state to the UI this often anyway (a UI that just opened)
local SIGNAL_STEP = 0.03       -- a signal change smaller than this isn't sent (Web Audio glides between updates)
local COM_MIN, COM_MAX = 118000, 136990   -- kHz; 136.975 is the top 25 kHz channel, 136.990 the top 8.33 one
local COM_COUNT = 1            -- COM radios this plane has (the spec's generic COM; airliners have 3-4)
local NM = 1852
local FT = 0.3048
local ANTENNA_FT = 30          -- a station's antenna above its airport (ours: no data; LATER: per station kind)
local FULL_FRAC = 0.7          -- full signal inside this fraction of the reach / ceiling (spec, tuned by ear later)
local AGE_SPREAD_S = 600       -- each station's message starts this much apart at most (not all in step)

-- OurAirports' frequency types that are weather broadcasts, and their kind
local KINDS = { ['ATIS'] = 'atis', ['D-ATIS'] = 'atis', ['ATIS DEP'] = 'atis',
  ['AWOS'] = 'awos', ['AWOS-3'] = 'awos', ['ASOS'] = 'asos', ['WX ASOS'] = 'asos' }
-- service volume per kind: AIM 4-1-13 (arrival ATIS: 20-60 NM, up to 25,000 ft AGL) and 7-1-10 (AWOS / ASOS on a
-- discrete VHF frequency: 25 NM, 10,000 ft AGL); docs/references/radios.md
local VOLUMES = {
  atis = { rangeNm = 60, ceilingFtAgl = 25000 },
  awos = { rangeNm = 25, ceilingFtAgl = 10000 },
  asos = { rangeNm = 25, ceilingFtAgl = 10000 },
}
local KIND_NAMES = { atis = 'ATIS', awos = 'AWOS', asos = 'ASOS' }
local PLAYER_FAR_NM = 1000     -- a player station's range bound: more than any radio horizon (LOS decides)

local log = function() end
local airports, settings, speech, atis
local status = { state = 'inactive', reason = 'not started' }
local byFreq = nil             -- kHz -> { station, ... }; built once the airports are loaded
local nStations = 0
local simT = 0                 -- game seconds since this module started (stands still while paused)
local rxIn, volIn, resendIn = 0, 0, 0
local master = 1               -- game master x Intercom x trim (before the pause)
local paused = false
local dirty = true             -- something the UI should hear about changed
local off = false             -- turned off (M.setOff, SYS DEBUG)
local forced = nil             -- tests: the signal every receiver gets (M.forceSignal), nil = the real one
local ptt = false              -- push to talk held: the mic's COM transmits
local players = {}             -- kHz -> { station, ... }: other players transmitting (M.setPlayers)

-- COM receivers: { active, standby (kHz), volume (0-1), squelch (true: overridden, the hiss is heard), monitor
-- (listen to standby too: stored, not heard yet) }
local com = {}
-- the audio panel: mic = the radio the mic transmits on (its receive is always on), rx = radios heard
local panel = { mic = 'com1', rx = { com1 = true } }
-- what each receiver hears: key ('com1') -> { st = station or nil, signal }
local heard = {}
local sent = {}                -- what the UI last got per receiver: { id, signal }

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'radio: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
  dirty = true
end

local function newCom() return { active = 121500, standby = 118000, volume = 0.8, squelch = false, monitor = false } end

local function validKhz(k) return type(k) == 'number' and k == math.floor(k) and k >= COM_MIN and k <= COM_MAX end

-- kHz from what was typed: 124650, 124.65 (MHz) or "124.650"; nil when outside the COM band
-- LATER: check the channel spacing (25 kHz, or 8.33 kHz as a setting, as real units' configuration) when tuning by
-- hand from the RADIO page (#99); the data's frequencies are taken as they are
local function toKhz(v)
  v = tonumber(v)
  if not v then return nil end
  if v < 1000 then v = v * 1000 end
  v = math.floor(v + 0.5)
  return validKhz(v) and v or nil
end

local function save()
  local ok, err = pcall(jsonWriteFile, SAVE_FILE, { com = com, panel = panel }, true)
  if not ok then log('E', 'radio: saving ' .. SAVE_FILE .. ' failed: ' .. tostring(err)) end
end

local function load()
  com = {}
  local ok, t = pcall(jsonReadFile, SAVE_FILE)
  local saved = ok and type(t) == 'table' and type(t.com) == 'table' and t.com or {}
  for i = 1, COM_COUNT do
    local c, s = newCom(), saved[i] or saved[tostring(i)]
    if type(s) == 'table' then
      if validKhz(s.active) then c.active = s.active end
      if validKhz(s.standby) then c.standby = s.standby end
      if type(s.volume) == 'number' then c.volume = math.max(0, math.min(1, s.volume)) end
      c.squelch = s.squelch == true
      c.monitor = s.monitor == true
    end
    com[i] = c
  end
end

-- stations from the airport data: each weather broadcast frequency. Some ATIS are on a VOR's voice channel, outside
-- the COM band (KSFO: 113.700): they're kept, a COM never tunes them; the NAV receiver will hear them (#98).
-- An airport listing ATIS and ASOS / AWOS on one frequency (KORD, KDPA: the automated station speaks there while the
-- tower is closed) is one station, the ATIS.
-- Built as a job of the frame scheduler (#111): ~30,000 frequency rows took ~18 ms in one frame, so it calls yield
-- every BUILD_YIELD_ROWS rows (coroutine.yield under the scheduler) and returns the finished tables; reception uses
-- them only once they're whole.
local BUILD_YIELD_ROWS = 250   -- rows between pauses (~0.2-0.5 ms of work)
local BUILD_DUE_S = 1          -- the stations' deadline once the airports are in (reception waits on them)
local function buildStations(yield)
  local fa, ft, fk = airports.freqs()
  local list, count = {}, 0
  local byId = {}
  for k = 1, #fk do
    if k % BUILD_YIELD_ROWS == 0 then yield(k / #fk) end   -- (the share done: paces the job)
    local kind = KINDS[ft[k]]
    local i = fa[k]
    local id = kind and (airports.ident(i) .. ':' .. fk[k])
    local dup = id and byId[id]
    if dup then
      if kind == 'atis' and dup.kind ~= 'atis' then
        dup.kind, dup.rangeNm, dup.ceilingFtAgl = kind, VOLUMES[kind].rangeNm, VOLUMES[kind].ceilingFtAgl
      end
    elseif kind then
      local lat, lon = airports.latLon(i)
      -- a fixed offset per station from its id, so stations aren't all at the same point of their message
      local h = 0
      for c = 1, #id do h = (h * 31 + id:byte(c)) % 1000003 end
      local st = { id = id, kind = kind, airport = i, ident = airports.ident(i), khz = fk[k], lat = lat, lon = lon,
        rangeNm = VOLUMES[kind].rangeNm, ceilingFtAgl = VOLUMES[kind].ceilingFtAgl, ageOffset = h % AGE_SPREAD_S,
        elevFt = nil, name = nil }
      byId[id] = st
      local l = list[fk[k]]
      if not l then l = {}; list[fk[k]] = l end
      l[#l + 1] = st
      count = count + 1
    end
  end
  return { byFreq = list, count = count }
end

-- hand the station build to the scheduler (once; byFreq is set when it's done)
local building = false
local function startBuild()
  building = true
  setStatus('inactive', 'building stations')
  local ok, why = scheduler.add({ id = 'radio stations', name = 'radio stations', inS = BUILD_DUE_S, pace = true,
    co = function() return buildStations(coroutine.yield) end,
    onDone = function(r)
      byFreq, nStations = r.byFreq, r.count
      local nf = 0
      for _ in pairs(byFreq) do nf = nf + 1 end
      log('I', string.format('radio: %d weather stations on %d frequencies', nStations, nf))
    end,
    -- (building stays true: a build that failed isn't retried every frame; reloading the core tries again)
    onError = function(e) setStatus('error', 'building stations: ' .. tostring(e)) end })
  if not ok then setStatus('error', 'building stations: ' .. tostring(why)) end
end

-- elevation and name from the airport's full record, read once per station (when it's first in reach)
local function details(st)
  if st.name then return end   -- (players' stations come with theirs)
  local a = airports.get(st.airport)
  st.elevFt = a and a.elevFt or 0
  st.name = a and a.name or st.ident
end

-- full inside FULL_FRAC of the limit, falling straight to 0 at it
local function fade(x)
  if x <= FULL_FRAC then return 1 end
  if x >= 1 then return 0 end
  return (1 - x) / (1 - FULL_FRAC)
end

-- the strongest station on kHz for a plane at lat / lon, altM (m MSL): station, signal (0-1); nil, 0 for none
-- LATER: signal from path loss (an estimated power per station kind, about -6 dB per doubling of distance) instead of
-- the service volume's fixed edge: the volumes are protected ones, real signals carry past them at altitude (#104)
local function receive(khz, lat, lon, altM)
  local best, bestS, nearest = nil, 0, math.huge
  local altFt = altM / FT
  for pass = 1, 2 do   -- (the airports' stations, then the players transmitting)
    local list = (pass == 1 and byFreq and byFreq[khz]) or (pass == 2 and players[khz]) or {}
    for _, st in ipairs(list) do
      local dNm = geo.distance(lat, lon, st.lat, st.lon) / NM
      if forced then   -- (tests: the nearest station on the frequency, at the forced signal)
        if dNm < nearest then best, nearest = st, dNm end
      elseif dNm < st.rangeNm then   -- (the service volume bounds the reach: farther ones need no more work)
        details(st)
        local hFt = math.max(0, altFt - st.elevFt)
        local losNm = 1.23 * (math.sqrt(hFt) + math.sqrt(st.antennaFt or ANTENNA_FT))
        local reach = math.min(st.rangeNm, losNm)
        local s = fade(dNm / reach) * fade(hFt / st.ceilingFtAgl)
        if s > bestS then best, bestS = st, s end
      end
    end
  end
  if forced then
    if best then details(best) end
    return best, best and forced or 0
  end
  return best, bestS
end

local function readVolume()
  local gs = rawget(_G, 'settings')   -- (the game's settings, not ours)
  local m, ic = 1, 1
  if gs and gs.getValue then
    m = tonumber(gs.getValue('AudioMasterVol')) or 1
    ic = tonumber(gs.getValue('AudioIntercomVol')) or 1
  end
  local trim = tonumber(settings and settings.get().radioTrimDb) or 0
  local v = math.max(0, math.min(1, m)) * math.max(0, math.min(1, ic)) * 10 ^ (trim / 20)
  if math.abs(v - master) > 0.001 then master = v; dirty = true end
end

-- the other players on the flight network (net.peers: id -> { name, s = { tx, lat, lon, alt, agl } }), read at each
-- reception tick
local peerSrc = nil
function M.setPlayers(peers) peerSrc = peers end

-- work out reception at the next update rather than at the next tick (a player's voice has just started, #155)
function M.refresh() rxIn = 0 end

-- players transmitting, by frequency, as stations (see the header); a player with no position yet can't be heard
local function buildPlayers()
  players = {}
  for id, p in pairs(peerSrc or {}) do
    local s = p.s or {}
    local khz = tonumber(s.tx)
    if khz and tonumber(s.lat) and tonumber(s.lon) and tonumber(s.alt) then
      local agl = math.max(0, tonumber(s.agl) or 0)
      local l = players[khz]
      if not l then l = {}; players[khz] = l end
      l[#l + 1] = { id = 'player:' .. id, kind = 'player', ident = p.name, name = p.name, khz = khz,
        lat = s.lat, lon = s.lon, elevFt = (s.alt - agl) / FT, antennaFt = agl / FT,
        rangeNm = PLAYER_FAR_NM, ceilingFtAgl = math.huge }
    end
  end
end

-- ---- API ---------------------------------------------------------------------------------------------

function M.init(logFn, airportsMod, settingsMod, speechMod, atisMod)
  log, airports, settings, speech, atis = logFn or log, airportsMod, settingsMod, speechMod, atisMod
  load()
  setStatus('inactive', 'airports not loaded')
end

-- every frame. fields: the flight state's fields (lat, lon, alt); isPaused: the game is paused
function M.update(dtReal, dtSim, fields, isPaused)
  simT = simT + (dtSim or 0)
  if isPaused ~= paused then paused = isPaused; dirty = true end
  volIn = volIn - dtReal
  if volIn <= 0 then volIn = VOLUME_EVERY_S; readVolume() end
  if off then
    setStatus('inactive', 'turned off (SYS DEBUG)')
    for i in ipairs(com) do heard['com' .. i] = { st = nil, signal = 0, rt = 0 } end
    return
  end
  if not byFreq then
    if not airports.ready() then
      local as = airports.status()
      setStatus(as.state == 'error' and 'error' or 'inactive', 'airports ' .. tostring(as.state))
      return
    end
    if not building then startBuild() end
    return
  end
  rxIn = rxIn - dtReal
  if rxIn > 0 then return end
  rxIn = RX_EVERY_S
  buildPlayers()
  local lat, lon, alt = fields and fields.lat, fields and fields.lon, fields and fields.alt
  local havePos = lat and lon and alt
  if havePos then setStatus('ok', nil) else setStatus('inactive', 'no position (BeamNG.Earth only)') end
  for i, c in ipairs(com) do
    local key = 'com' .. i
    local st, s = nil, 0
    if havePos and not (ptt and panel.mic == key) then st, s = receive(c.active, lat, lon, alt) end
    -- (the report's time: a new METAR makes a new message, which the UI must hear of)
    local rt = st and st.kind ~= 'player' and atis and atis.reportTime(st) or 0
    heard[key] = { st = st, signal = s, rt = rt }
    local was = sent[key]
    if not was or was.id ~= (st and st.id) or math.abs(was.signal - s) >= SIGNAL_STEP or (s == 0) ~= (was.signal == 0)
      or was.rt ~= rt then
      dirty = true
    end
  end
end

-- the radio state for the UI when something changed (or now and then); nil otherwise. The "state out" contract
-- (spec): receivers, the audio panel, what each receiver hears, the volume.
function M.message(dtReal)
  resendIn = resendIn - dtReal
  if not dirty and resendIn > 0 then return nil end
  dirty, resendIn = false, RESEND_S
  local rx = {}
  for i, c in ipairs(com) do
    local key = 'com' .. i
    local h = heard[key] or { signal = 0 }
    local st = h.st
    sent[key] = { id = st and st.id, signal = h.signal, rt = h.rt }
    rx[key] = { kind = 'com', index = i, active = c.active, standby = c.standby, volume = c.volume,
      squelch = c.squelch, monitor = c.monitor, signal = h.signal,
      station = st and st.kind == 'player' and {
        -- a player transmitting: their voice arrives as frames (net.lua -> 'BeamNGFlightVoice'), played by the UI
        -- on the receiver whose station this is
        id = st.id, kind = st.kind, ident = st.ident, name = st.name, khz = st.khz, label = st.name,
        source = { type = 'external' },
      } or st and {
        id = st.id, kind = st.kind, ident = st.ident, name = st.name, khz = st.khz,
        label = st.ident .. ' ' .. KIND_NAMES[st.kind],
        -- how its audio is made: a looping text message written from the airport's METAR (atis.lua), spoken item by
        -- item by the speech engine (speech.lua; the UI asks for each item before it plays it). ageS: game seconds
        -- into the broadcast, so where the message is follows the game clock.
        -- LATER: speech plays at real speed while ageS follows game time; on slow motion or a time jump, re-sync at
        -- the next item boundary or ignore it (spec, Open 1)
        source = { type = 'text', loop = true, message = atis and atis.message(st) or nil },
        ageS = simT + st.ageOffset,
      } or nil }
  end
  return { status = M.status(), rx = rx, panel = panel, ptt = ptt, master = (paused or off) and 0 or master, paused = paused, off = off,
    stations = nStations }
end

-- turn the radios off (true) or on again (SYS DEBUG); the UI hears of it at once
function M.setOff(v)
  v = v == true
  if v == off then return end
  off, dirty = v, true
  rxIn = 0   -- (on again: reception at once, not at the next tick)
  log('I', 'radio: turned ' .. (off and 'off' or 'on'))
end

-- the part's state; trouble in the UI's audio out (M.audioError) counts as an error too
local audioErr = nil
function M.status()
  if audioErr and status.state ~= 'error' then return { state = 'error', reason = audioErr } end
  return status
end

-- the UI's audio out reports trouble (radio/radio.js: a clip that won't load, Web Audio failing); nil when fine
function M.audioError(err)
  err = err and tostring(err) or nil
  if err ~= audioErr then log(err and 'E' or 'I', 'radio: ' .. (err or 'audio out ok')) end
  audioErr = err
end

-- tests: every receiver hears the nearest station on its frequency at signal s (0-1), whatever the distance; nil
-- ends it. To hear the fading effects parked: python3 dev/remote.py lua 'package.loaded["beamngFlight/radio"].forceSignal(0.2)'
function M.forceSignal(s)
  s = tonumber(s)
  forced = s and math.max(0, math.min(1, s)) or nil
  rxIn, dirty = 0, true
end

-- what a receiver on khz would hear at lat / lon, altM (m MSL): the station's label and the signal (tests, and later
-- the RADIO page's nearest-station name)
function M.receiveAt(khz, lat, lon, altM)
  local st, s = receive(khz, lat, lon, altM)
  return st and (st.kind == 'player' and st.name or (st.ident .. ' ' .. KIND_NAMES[st.kind])) or nil, s
end

-- our radio's part of the flight network's state (net.lua): the COMs' active frequencies (kHz, by number) and the
-- one we transmit on (nil when not)
function M.netState()
  local list = {}
  for i, c in ipairs(com) do list[i] = c.active end
  local mic = com[tonumber(panel.mic:match('^com(%d+)$') or 1)]
  return { com = list, tx = (ptt and not off and mic) and mic.active or nil }
end

-- commands (core.radio; from the MFD's RADIO page, #99; dev: python3 dev/remote.py lua 'beamngFlight_core.radio(...)'):
-- 'get' (send the state), 'ptt' true / false (push to talk held), 'standby' f, 'active' f (f in kHz or MHz), 'swap', 'volume' 0-1, 'squelch' true / false, each for COM n (default
-- 1). Returns a message for the MFD's message line when refused.
function M.command(cmd, a, n)
  if cmd == 'get' then dirty = true; return end   -- (the UI's audio just started: send the state next frame)
  if cmd == 'ptt' then   -- push to talk: a held key (true while held), not saved
    local v = a == true or a == 'true' or a == 1
    if v ~= ptt then ptt, rxIn, dirty = v, 0, true; log('D', 'radio: push to talk ' .. (v and 'on' or 'off')) end
    return
  end
  local c = com[tonumber(n) or 1]
  if not c then return 'no COM ' .. tostring(n) end
  if cmd == 'standby' or cmd == 'active' then
    local k = toKhz(a)
    if not k then return 'COM: ' .. tostring(a) .. ' is outside 118.000-136.990' end
    c[cmd] = k
  elseif cmd == 'swap' then
    c.active, c.standby = c.standby, c.active
  elseif cmd == 'volume' then
    local v = tonumber(a)
    if not v then return 'COM volume: ' .. tostring(a) end
    c.volume = math.max(0, math.min(1, v))
  elseif cmd == 'squelch' then
    c.squelch = a == true or a == 'true' or a == 1
  else
    return 'unknown radio command ' .. tostring(cmd)
  end
  save()
  rxIn, dirty = 0, true   -- (heard at once: reception runs next frame)
end

return M
