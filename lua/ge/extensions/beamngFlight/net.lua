-- The flight network, game side (#151, #154; docs/feature-specs/network.md): our plane's state out to the other
-- players, theirs in. Game Lua can't reach the network, so it goes through the companion (companion.lua), which
-- talks to a BeamNG.Flight server: a relay anyone runs (we host none) whose address the player sets.
--
-- How it works, in plain words:
-- - Settings: netServer (the server's address, "host" or "host:port"; empty = off) and netName (what the others see
--   us as, until there are accounts). Both in settings.json, set on the MFD's SYS page (sys.vue).
-- - Our state, whole, every STATE_EVERY_S and soon after it changes (a tuning, push-to-talk): where we are (lat, lon,
--   alt and agl in m) and the radio's part (radio.netState: the COM frequencies, the one we transmit on). Whole, not
--   changes: UDP may lose one, the next one makes up for it.
-- - The other players: the latest state of each, by the server's id, dropped when the server says they're gone or
--   when not heard from for STALE_S. Other parts read them (M.peers): the radio makes a transmitting player a station
--   at their place, so who hears whom follows the radio's line of sight.
-- - Voice (#155): push to talk starting or ending tells the companion at once ('voiceTx' with the frequency, or
--   none): it opens the microphone and sends the sound to the server itself (companion voice.py), never through
--   here. Others' voice comes back as frames ('netVoice': talker id, sequence, codec, the sound in base64), kept
--   here until core hands them to the UI (M.takeVoice), which plays each one on the receiver hearing that talker
--   (radio/voice.js). A frame also marks its talker as transmitting at once and has the radio work out reception
--   now, so the first words aren't lost waiting for their next state or the radio's next tick.
--   Mic level (settings): automatic gain unless micAutoGain is false, then micGainDb (dB) by hand; sent with each
--   push (voice.py does the gain).
-- - Status: inactive with a reason when off, without the companion or without an answer from the server (normal
--   states); error when the server refuses us (another protocol version, full).

local M = {}

local STATE_EVERY_S = 1      -- whole state this often
local CHANGE_GAP_S = 0.1     -- a changed state goes out at most this soon after the last one (push-to-talk taps)
local STALE_S = 10           -- a player not heard from this long is dropped (they send every second)
local NAME_DEFAULT = 'player'
local VOICE_KEEP = 50        -- voice frames kept for the UI at most (1 s of one talker; core takes them every frame)

local log = function() end
local companion, settings, radio
local status = { state = 'inactive', reason = 'not started' }
local peers = {}             -- id -> { name, s (their state), age (s since heard) }
local link = nil             -- the companion's netStatus: { state, reason, id, players }
local sentServer = nil       -- the address last told to the companion (nil: not told since it connected)
local wasUp = false
local stateIn = 0
local lastKey = nil          -- what the last state said that matters at once (the radio's part)
local sinceSent = 0
local voiceTx = nil          -- the frequency the companion was last told we talk on (nil: not talking)
local voice = {}             -- others' voice frames not yet given to the UI, oldest first
local voiceStatus = nil      -- the companion's voiceStatus: { state, reason } (the microphone)

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'net: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

local function onPeer(msg)
  local id = tonumber(msg.id)
  if not id or type(msg.s) ~= 'table' then return end
  local p = peers[id]
  if not p then log('I', 'net: ' .. tostring(msg.name) .. ' (#' .. id .. ') is on the network') end
  peers[id] = { name = tostring(msg.name or '?'), s = msg.s, age = 0 }
end

local function onGone(msg)
  if msg.id == 'all' then peers = {}; return end   -- (the server went quiet: no one is known any more)
  local id = tonumber(msg.id)
  if id and peers[id] then
    log('I', 'net: ' .. peers[id].name .. ' (#' .. id .. ') left')
    peers[id] = nil
  end
end

local function onVoice(msg)
  local id, khz = tonumber(msg.id), tonumber(msg.khz)
  if not id or not khz or type(msg.d) ~= 'string' then return end
  local p = peers[id]
  if p and tonumber(p.s.tx) ~= khz then
    p.s.tx = khz          -- (talking now, ahead of their next state)
    radio.refresh()
  end
  if #voice >= VOICE_KEEP then table.remove(voice, 1) end
  voice[#voice + 1] = { id = id, seq = msg.seq, codec = msg.codec, d = msg.d }
end

local function onVoiceStatus(msg)
  local st = { state = tostring(msg.state), reason = msg.reason }
  if st.state == 'error' then log('E', 'net: voice: ' .. tostring(st.reason)) end
  voiceStatus = st
end

local function onStatus(msg)
  link = { state = tostring(msg.state), reason = msg.reason, id = msg.id, players = msg.players }
end

-- ---- API ---------------------------------------------------------------------------------------------

function M.init(logFn, companionMod, settingsMod, radioMod)
  log, companion, settings, radio = logFn or log, companionMod, settingsMod, radioMod
  companion.on('netPeer', onPeer)
  companion.on('netGone', onGone)
  companion.on('netStatus', onStatus)
  companion.on('netVoice', onVoice)
  companion.on('voiceStatus', onVoiceStatus)
  setStatus('inactive', 'no server set')
end

-- every frame. fields: the flight state's fields (lat, lon, alt, agl)
function M.update(dtReal, fields)
  for id, p in pairs(peers) do
    p.age = p.age + dtReal
    if p.age > STALE_S then
      log('I', 'net: ' .. p.name .. ' (#' .. id .. ') not heard from for ' .. STALE_S .. ' s')
      peers[id] = nil
    end
  end
  local cfg = settings.get()
  local server = type(cfg.netServer) == 'string' and cfg.netServer:match('^%s*(.-)%s*$') or ''
  local up = companion.connected()
  if not up then
    wasUp, sentServer, link, voiceTx, voiceStatus = false, nil, nil, nil, nil
    peers, voice = {}, {}
    setStatus('inactive', server == '' and 'no server set' or 'companion not running (the network goes through it)')
    return
  end
  if not wasUp or sentServer ~= server then
    wasUp, sentServer = true, server
    if server ~= '' then log('I', 'net: server ' .. server) end
    peers, link = {}, nil
    companion.send({ t = 'netServer', addr = server })
    stateIn = 0
  end
  if server == '' then setStatus('inactive', 'no server set'); return end
  if link and link.state == 'ok' then
    setStatus('ok', nil)
  elseif link then
    setStatus(link.state == 'error' and 'error' or 'inactive', link.reason)
  else
    setStatus('inactive', 'connecting to ' .. server)
  end
  local rs = radio.netState()
  -- push to talk: the companion's microphone opens and closes at once, not with the next state
  if rs.tx ~= voiceTx then
    voiceTx = rs.tx
    companion.send({ t = 'voiceTx', khz = voiceTx, autoGain = cfg.micAutoGain ~= false,
      gainDb = tonumber(cfg.micGainDb) or 0 })
  end
  -- our state: at its interval, or soon after the radio's part changed
  local key = jsonEncode(rs)
  stateIn, sinceSent = stateIn - dtReal, sinceSent + dtReal
  if stateIn > 0 and not (key ~= lastKey and sinceSent >= CHANGE_GAP_S) then return end
  stateIn, sinceSent, lastKey = STATE_EVERY_S, 0, key
  local s = { com = rs.com, tx = rs.tx }
  if fields and fields.lat and fields.lon then
    s.lat, s.lon, s.alt, s.agl = fields.lat, fields.lon, fields.alt, fields.agl
  end
  local name = type(cfg.netName) == 'string' and cfg.netName:match('^%s*(.-)%s*$') or ''
  companion.send({ t = 'netState', name = name ~= '' and name or NAME_DEFAULT, s = s })
end

-- the other players: id -> { name, s = { com = { kHz, ... }, tx = kHz or nil, lat, lon, alt, agl }, age }
function M.peers() return peers end

function M.status() return status end

-- others' voice frames since the last call, oldest first: { id, seq, codec, d (base64) }; for the UI
function M.takeVoice()
  if #voice == 0 then return nil end
  local out = voice
  voice = {}
  return out
end

-- for the flight state (the SYS page, the debug page)
function M.ui()
  local list = {}
  for id, p in pairs(peers) do
    list[#list + 1] = { id = id, name = p.name, com = p.s.com, tx = p.s.tx, age = math.floor(p.age * 10) / 10 }
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return { state = status.state, reason = status.reason, server = sentServer, id = link and link.id,
    players = link and link.players, peers = list, voice = voiceStatus }
end

return M
