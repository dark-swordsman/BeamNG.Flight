-- The speech engine (#95, docs/feature-specs/atis.md): makes the radio's spoken items into sound, in game Lua, and
-- hands the finished samples to the UI, which only plays them (ui/modules/apps/BeamNGFlight/radio/radio.js).
--
-- How it works, in plain words:
-- - An item is one sentence of a broadcast ("Wind two five zero at one one."), known by a key. Whoever makes the
--   message (the radio, later ATIS #61) registers each item's key with what to say; its length is known before it's
--   made, so the broadcast's timing can be worked out without any sound.
-- - The UI asks for an item shortly before it plays it (want: key, and how soon it's needed). The item is rendered by
--   the synthesizer (klatt.lua) in time slices, a few ms of each frame, so no frame is held up; the soonest needed
--   goes first. A finished item is kept (a few dozen, the oldest dropped) and sent to the UI as 16-bit samples in
--   base64 ('BeamNGFlightSpeech', sent by core.lua).
-- - An item's sound is made from its text by the front end (speechtext.lua: words to phonemes from a table made at
--   build time, phrase timing and the voice's tune) and the synthesizer. Until ATIS writes real messages (#61) every
--   text station says the seven test items below.

local M = {}

local ffi = require('ffi')
local klatt = require('beamngFlight/klatt')
local text = require('beamngFlight/speechtext')   -- the front end: sentences to phonemes, timing and pitch

local SLICE_S = 0.003          -- render time per frame (LATER: the frame scheduler decides, #106)
local CACHE_MAX = 32           -- finished items kept (~44 KB of samples a second of speech each)
local MAX_JOBS = 16            -- items waiting to be made at once; more wants than that are refused (and asked again)

local log = function() end
local send = function() end    -- (key, rate, n, base64): to the UI
local status = { state = 'inactive', reason = 'not started' }
local b64 = nil                -- LuaSocket's mime.b64 (C)
local items = {}               -- key -> { input = synthesizer input, durS }
local cache, cacheOrder = {}, {}   -- key -> { rate, n, data (base64) }; keys oldest first
local jobs = {}                -- key -> { job, due (os.clock time it's needed by) }
local nJobs = 0

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'speech: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

local function remember(key, entry)
  if not cache[key] then cacheOrder[#cacheOrder + 1] = key end
  cache[key] = entry
  while #cacheOrder > CACHE_MAX do   -- (bounded: the list shrinks every pass)
    cache[table.remove(cacheOrder, 1)] = nil
  end
end

-- A WAV file's 44-byte header for n 16-bit mono samples: the UI then decodes the item with the browser's own decoder
-- (decodeAudioData, off its JS thread) instead of a loop in the UI's slow JS (docs/QUIRKS.md)
local function le(v, bytes)
  local t = {}
  for i = 1, bytes do t[i] = string.char(v % 256); v = math.floor(v / 256) end
  return table.concat(t)
end
local function wavHeader(rate, n)
  return 'RIFF' .. le(36 + n * 2, 4) .. 'WAVEfmt ' .. le(16, 4) .. le(1, 2) .. le(1, 2) .. le(rate, 4) .. le(rate * 2, 4)
    .. le(2, 2) .. le(16, 2) .. 'data' .. le(n * 2, 4)
end

-- ---- API ---------------------------------------------------------------------------------------------

function M.init(logFn, sendFn)
  log, send = logFn or log, sendFn or send
  local ok, mime = pcall(require, 'mime')
  if not ok or type(mime) ~= 'table' or not mime.b64 then
    setStatus('error', 'LuaSocket mime.b64 not found: no way to send samples to the UI')
    return
  end
  b64 = mime.b64
  setStatus('ok', nil)
end

-- an item to be said: key, the synthesizer's input ({ total, segs, f0 }: klatt.lua). Returns its length in seconds.
-- The same key again with new input drops what was made for it.
function M.register(key, input)
  local old = items[key]
  if old and old.input ~= input then
    cache[key] = nil
    for i, k in ipairs(cacheOrder) do if k == key then table.remove(cacheOrder, i); break end end
  end
  local durS = (tonumber(input and input.total) or 0) / klatt.FS
  items[key] = { input = input, durS = durS }
  return durS
end

-- the UI needs item key in about inS seconds: sent at once if made, else made (soonest needed first) and sent when done
function M.want(key, inS)
  if not b64 then return end
  local c = cache[key]
  if c then send(key, c.rate, c.n, c.data); return end
  local due = os.clock() + math.max(0, tonumber(inS) or 0)
  local j = jobs[key]
  if j then j.due = math.min(j.due, due); return end
  local it = items[key]
  if not it then log('W', 'speech: asked for unknown item ' .. tostring(key)); return end
  if nJobs >= MAX_JOBS then return end
  -- maxTime: how long until the sound is needed, for the frame scheduler to weigh (#106)
  local job, err = klatt.new(it.input, { maxTime = math.max(0, tonumber(inS) or 0), log = log })
  if not job then setStatus('error', err); return end
  jobs[key] = { job = job, due = due }
  nJobs = nJobs + 1
end

-- every frame: the soonest needed item gets this frame's slice
function M.update()
  if nJobs == 0 then return end
  local key, best = nil, nil
  for k, j in pairs(jobs) do if not best or j.due < best.due then key, best = k, j end end
  local ok, done = pcall(best.job.step, best.job, SLICE_S)
  if not ok then
    jobs[key], nJobs = nil, nJobs - 1
    setStatus('error', 'rendering ' .. tostring(key) .. ': ' .. tostring(done))
    return
  end
  if not done then return end
  jobs[key], nJobs = nil, nJobs - 1
  local job = best.job
  local late = os.clock() - best.due
  if late > 0 then log('W', string.format('speech: %s ready %.0f ms after it was needed', key, late * 1000)) end
  local entry = { rate = klatt.FS, n = job.n, data = b64(wavHeader(klatt.FS, job.n) .. ffi.string(job.pcm, job.n * 2)) }
  remember(key, entry)
  send(key, entry.rate, entry.n, entry.data)
end

-- The test broadcast every text station says until ATIS writes real ones (#61): its items registered, and the message
-- as the radio describes it to the UI: { items = { { key, durS, text } }, gapS }. 600 ms between items (dark,
-- 2026-12-09, by ear; 750 at first, from a real broadcast: docs/feature-specs/atis.md).
local TEST_TEXTS = {
  'Los Angeles International Airport information Quebec, one niner five three zulu.',
  'Wind two five zero at one one.',
  'Visibility one zero.',
  'Sky condition, few clouds at two thousand five hundred.',
  'Temperature one six, dew point zero one.',
  'Altimeter three zero zero one.',
  'Advise on initial contact you have information Quebec.',
}
local testMessage = nil
-- (each load of this module names its items anew: the UI keeps decoded items by key, so after a reload, with the
-- synthesizer perhaps changed, it asks for fresh ones rather than playing the old)
local GEN = string.format('%x', math.floor(os.clock() * 1000) % 0x100000)
function M.testMessage()
  if testMessage then return testMessage end
  local list = {}
  for i, s in ipairs(TEST_TEXTS) do
    local input, why = text.compose(s)
    if not input then
      setStatus('error', 'test message: ' .. (type(why) == 'table' and ('no pronunciation for ' .. table.concat(why, ', ')) or tostring(why)))
      return nil
    end
    local key = 'test:' .. i .. '@' .. GEN
    list[i] = { key = key, durS = M.register(key, input), text = s }
  end
  testMessage = { items = list, gapS = 0.6 }
  return testMessage
end

function M.status() return status end

-- tests: what's made and waiting
function M.info()
  local w = {}
  for k, j in pairs(jobs) do w[#w + 1] = k .. string.format(' (%.0f%%)', 100 * j.job.fi / math.max(1, j.job.n / 110)) end
  return { cached = cacheOrder, making = w, items = (function() local n = 0; for _ in pairs(items) do n = n + 1 end; return n end)() }
end

return M
