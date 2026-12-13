-- BeamMP event-path test (#146; development only: the local server sends it to the game as a client mod zip,
-- dev/beammp.sh). Once in a BeamMP session it measures what docs/feature-specs/beammp-research.md asks (open question
-- 1): round trips through game -> launcher -> server -> launcher -> game, using the test plugin's echo (bngfPing ->
-- bngfPong). Three phases, one after another, results logged with the tag 'beamngFlightMpTest':
--   1. rtt: 20 small pings, one a second (latency at rest);
--   2. size: one ping each of 1, 10, 100 and 500 KB (does it arrive, how long);
--   3. stream: 10 s at 50 messages/s of 216 bytes (a 20 ms frame of 8 kHz mu-law voice as base64): how many come
--      back, round-trip spread, and the gaps between arrivals (jitter).
-- It also logs which mods are active once the session starts (which mods BeamMP turned off, open question 3).
-- Clock: os.clockhp (seconds, high precision; real time, which is right for measuring the network).
local M = {}
local TAG = 'beamngFlightMpTest'

local now = os.clockhp
local phase, started, nextAt, seq = nil, false, 0, 0
local sent, rtts, arrivals = {}, {}, {}
local SIZES = { 1024, 10240, 102400, 512000 }
local sizeIdx = 0

-- Payload: "<seq>|<send time>|<padding>"; padding letters only (BeamMP's launcher mangles some byte pairs, see the
-- research doc), so the data stays plain text.
local function payload(n, size)
  local head = seq .. '|' .. string.format('%.6f', now()) .. '|'
  return head .. string.rep('a', math.max(0, size - #head))
end

local function send(size)
  seq = seq + 1
  sent[seq] = now()
  TriggerServerEvent('bngfPing', payload(seq, size))
end

local function stats(list)
  if #list == 0 then return 'none' end
  local s = {}
  for i, v in ipairs(list) do s[i] = v end
  table.sort(s)
  return string.format('n=%d min=%.1f median=%.1f p95=%.1f max=%.1f ms', #s, s[1] * 1000, s[math.ceil(#s / 2)] * 1000,
    s[math.ceil(#s * 0.95)] * 1000, s[#s] * 1000)
end

local function onPong(data)
  local n = tonumber(data:match('^(%d+)|'))
  if not n or not sent[n] then return end
  local t = now()
  rtts[#rtts + 1] = t - sent[n]
  arrivals[#arrivals + 1] = t
  if phase == 'size' then
    log('I', TAG, string.format('size %d bytes: back in %.1f ms', #data, (t - sent[n]) * 1000))
  end
  sent[n] = nil
end

local function logMods()
  local active = {}
  for name, mod in pairs(core_modmanager.getMods() or {}) do
    if mod.active then active[#active + 1] = name end
  end
  table.sort(active)
  log('I', TAG, 'active mods in the session: ' .. table.concat(active, ', '))
end

local function startPhase(p)
  phase, rtts, arrivals, sent = p, {}, {}, {}
  log('I', TAG, 'phase ' .. p)
end

local function finishStream(t0)
  local gaps = {}
  for i = 2, #arrivals do gaps[#gaps + 1] = arrivals[i] - arrivals[i - 1] end
  log('I', TAG, 'stream: ' .. #rtts .. ' of 500 back; rtt ' .. stats(rtts) .. '; gaps ' .. stats(gaps))
end

local streamT0, streamSent, rttCount = 0, 0, 0
local carSince -- when the player's vehicle first existed (os.clockhp), nil before

function M.onUpdate()
  if not (MPCoreNetwork and MPCoreNetwork.isMPSession and MPCoreNetwork.isMPSession() and AddEventHandler) then return end
  -- Wait for the level to load (a vehicle exists) and then 10 s more for the join to settle (the server syncs the
  -- other players' cars): pings sent during either come back seconds late.
  local t = now()
  if not started then
    if not be:getPlayerVehicle(0) then carSince = nil return end
    carSince = carSince or t
    if t - carSince < 10 then return end
  end
  if not started then
    started = true
    AddEventHandler('bngfPong', onPong, TAG)
    logMods()
    startPhase('rtt')
    nextAt = t + 2
  end
  if phase == 'rtt' then
    if t >= nextAt then
      if rttCount < 20 then
        rttCount = rttCount + 1
        send(64)
        nextAt = t + 1
      else
        log('I', TAG, 'rtt: ' .. stats(rtts))
        startPhase('size')
        nextAt = t + 1
      end
    end
  elseif phase == 'size' then
    if t >= nextAt then
      sizeIdx = sizeIdx + 1
      if SIZES[sizeIdx] then
        send(SIZES[sizeIdx])
        nextAt = t + 5
      else
        startPhase('stream')
        streamT0, streamSent = t + 1, 0
      end
    end
  elseif phase == 'stream' then
    -- Send every frame that's due (50/s), however the game's frame rate falls.
    local due = math.min(500, math.floor((t - streamT0) / 0.02) + 1)
    while t >= streamT0 and streamSent < due do -- bounded: streamSent rises to due (at most 500)
      streamSent = streamSent + 1
      send(216)
    end
    if t >= streamT0 + 12 then
      finishStream()
      phase = 'done'
      log('I', TAG, 'done')
    end
  end
end

return M
