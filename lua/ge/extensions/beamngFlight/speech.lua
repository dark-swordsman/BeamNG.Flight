-- The speech engine (#95, docs/feature-specs/atis.md): makes the radio's spoken items into sound, in game Lua, and
-- hands the finished samples to the UI, which only plays them (ui/modules/apps/BeamNGFlight/radio/radio.js).
--
-- How it works, in plain words:
-- - An item is one sentence of a broadcast ("Wind two five zero at one one."), known by a key. Whoever makes the
--   message (ATIS, atis.lua) registers each item's key with what to say; its length is known before it's
--   made, so the broadcast's timing can be worked out without any sound.
-- - The UI asks for an item shortly before it plays it (want: key, and how soon it's needed). The item is rendered by
--   the synthesizer (klatt.lua) as a job of the frame scheduler (scheduler.lua): a few ms of each frame, shared with
--   the other background work, the soonest needed first. A finished item is kept (a few dozen, the oldest dropped) and sent to the UI as 16-bit samples in
--   base64 ('BeamNGFlightSpeech', sent by core.lua).
-- - An item's sound is made from its text by the front end (speechtext.lua: words to phonemes from a table made at
--   build time, phrase timing and the voice's tune) and the synthesizer. The messages are written by atis.lua (#61).

local M = {}

local ffi = require('ffi')
local klatt = require('beamngFlight/klatt')
local scheduler = require('beamngFlight/scheduler')

local CACHE_MAX = 32           -- finished items kept (~44 KB of samples a second of speech each)
local MAX_JOBS = 16            -- items waiting to be made at once; more wants than that are refused (and asked again)

local log = function() end
local send = function() end    -- (key, rate, n, base64): to the UI
local status = { state = 'inactive', reason = 'not started' }
local b64 = nil                -- LuaSocket's mime.b64 (C)
local items = {}               -- key -> { input = synthesizer input, durS }
local cache, cacheOrder = {}, {}   -- key -> { rate, n, data (base64) }; keys oldest first
local jobs = {}                -- key -> the render job (klatt.lua), while the scheduler has it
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

-- an item no longer needed (a message replaced by a newer one): its input and sound dropped
function M.forget(key)
  items[key] = nil
  if cache[key] then
    cache[key] = nil
    for i, k in ipairs(cacheOrder) do if k == key then table.remove(cacheOrder, i); break end end
  end
  if jobs[key] then jobs[key], nJobs = nil, nJobs - 1; scheduler.cancel('speech:' .. key) end
end

-- the UI needs item key in about inS seconds: sent at once if made, else made by the scheduler (deadline: inS) and
-- sent when done
function M.want(key, inS)
  if not b64 then return end
  local c = cache[key]
  if c then send(key, c.rate, c.n, c.data); return end
  inS = math.max(0, tonumber(inS) or 0)
  if jobs[key] then scheduler.hurry('speech:' .. key, inS); return end
  local it = items[key]
  if not it then log('W', 'speech: asked for unknown item ' .. tostring(key)); return end
  if nJobs >= MAX_JOBS then return end
  local job, err = klatt.new(it.input, { maxTime = inS, log = log })
  if not job then setStatus('error', err); return end
  local function drop() if jobs[key] == job then jobs[key], nJobs = nil, nJobs - 1 end end
  local ok, why = scheduler.add({ id = 'speech:' .. key, name = 'speech', inS = inS,
    step = function(budget) return job:step(budget) end,
    onDone = function()
      drop()
      local entry = { rate = klatt.FS, n = job.n, data = b64(wavHeader(klatt.FS, job.n) .. ffi.string(job.pcm, job.n * 2)) }
      remember(key, entry)
      send(key, entry.rate, entry.n, entry.data)
    end,
    onError = function(e) drop(); setStatus('error', 'rendering ' .. tostring(key) .. ': ' .. tostring(e)) end })
  if not ok then log('W', 'speech: ' .. tostring(key) .. ' not made: ' .. tostring(why)); return end
  jobs[key] = job
  nJobs = nJobs + 1
end

function M.status() return status end

-- tests: what's made and waiting
function M.info()
  local w = {}
  for k, j in pairs(jobs) do w[#w + 1] = k .. string.format(' (%.0f%%)', 100 * j.fi / math.max(1, j.n / 110)) end
  return { cached = cacheOrder, making = w, items = (function() local n = 0; for _ in pairs(items) do n = n + 1 end; return n end)() }
end

return M
