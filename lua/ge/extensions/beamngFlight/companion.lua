-- The link to our companion add-on (docs/feature-specs/companion.md, #107): a program beside the game, started from
-- BeamNG.Earth's Add-ons page, that does what game Lua can't (reach the internet: docs/QUIRKS.md, #28).
--
-- How it works, in plain words:
-- - The companion listens on 127.0.0.1:51930. This side connects (without waiting: a connect in progress is checked
--   each frame) and, while it isn't there, tries again every few seconds. Not running is a normal state ('inactive',
--   with the reason "companion not running"), not an error: the parts that use it say what they're missing.
-- - They talk in JSON lines (one object per line, `t` its type). On connecting both say hello with their protocol
--   version; a different one is an error with the fix in its reason (update the companion, or the mod).
-- - Messages from the companion go to whoever registered for their type (M.on: metar.lua for 't = metar'); its log
--   lines go into beamng.log. The plane's place goes to the companion every few seconds ("pose": the METARs follow
--   the plane).
-- - Bounded per frame: at most MAX_READS reads and one send pass; a companion flooding more than MAX_BUF without a
--   line end is cut off.

local M = {}

local PORT = 51930
local PROTO = 1                -- the line protocol's version (the companion's PROTO)
local RETRY_S = 5              -- connect again this often while it isn't there
local HELLO_S = 5              -- an answer to hello within this, or the connection is dropped
local POSE_EVERY_S = 5         -- the plane's place to the companion this often
local MAX_READS = 64           -- socket reads per frame
local CHUNK = 65536
local MAX_BUF = 4 * 1024 * 1024
local MAX_LINES = 64           -- messages handled per frame (the rest wait for the next)

local log = function() end
local modVersion = function() return 'dev' end
local socket = nil
local status = { state = 'inactive', reason = 'not started' }
local conn, phase = nil, 'down'   -- down, connecting, hello (waiting for its answer), up
local retryIn, helloIn, poseIn = 0, 0, 0
local inbuf, outbuf = '', ''
local handlers = {}            -- message type -> fn(msg)
local peer = nil               -- the companion's hello: { version, services }

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'companion: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

local NOT_RUNNING = "companion not running (BeamNG.Earth's Add-ons page: BeamNG.Flight companion, Start)"

local function drop(st, reason)
  if conn then pcall(conn.close, conn) end
  conn, phase, peer = nil, 'down', nil
  inbuf, outbuf = '', ''
  retryIn = RETRY_S
  setStatus(st, reason)
end

local function queue(msg)
  local ok, line = pcall(jsonEncode, msg)
  if ok and line then outbuf = outbuf .. line:gsub('\n', ' ') .. '\n' end
end

local function opened()
  phase, helloIn = 'hello', HELLO_S
  queue({ t = 'hello', proto = PROTO, mod = modVersion() })
end

local function tryConnect()
  local c = socket.tcp()
  if not c then drop('error', 'no TCP socket'); return end
  c:settimeout(0)
  local ok, err = c:connect('127.0.0.1', PORT)
  conn = c
  if ok then opened()
  elseif err == 'timeout' or err == 'Operation already in progress' then phase = 'connecting'
  else drop('inactive', NOT_RUNNING) end
end

local function handle(msg)
  local t = msg.t
  if phase == 'hello' then
    if t ~= 'hello' then return end
    if tonumber(msg.proto) ~= PROTO then
      local fix = (tonumber(msg.proto) or 0) < PROTO and 'update the companion from BeamNG.Earth\'s Add-ons page'
        or 'update BeamNG.Flight'
      drop('error', string.format('companion %s speaks protocol %s, this mod %d: %s', tostring(msg.version),
        tostring(msg.proto), PROTO, fix))
      retryIn = 60   -- (no use asking every 5 s)
      return
    end
    peer = { version = tostring(msg.version), services = type(msg.services) == 'table' and msg.services or {} }
    phase, poseIn = 'up', 0
    setStatus('ok', nil)
    log('I', 'companion: connected, version ' .. peer.version .. ', services ' .. table.concat(peer.services, ', '))
    return
  end
  if t == 'log' then
    local lv = (msg.level == 'E' or msg.level == 'W') and msg.level or 'I'
    log(lv, 'companion says: ' .. tostring(msg.msg))
    return
  end
  local fn = handlers[t]
  if fn then
    local ok, err = pcall(fn, msg)
    if not ok then log('E', 'companion: handling ' .. tostring(t) .. ': ' .. tostring(err)) end
  end
end

local function readLines()
  for _ = 1, MAX_READS do
    local data, err, part = conn:receive(CHUNK)
    data = data or part
    if data and #data > 0 then inbuf = inbuf .. data end
    if err == 'closed' then drop('inactive', NOT_RUNNING); return end
    if err then break end   -- ('timeout': nothing more this frame)
  end
  local n = 0
  while n < MAX_LINES do   -- (bounded: each pass takes one line off the buffer)
    local e = inbuf:find('\n', 1, true)
    if not e then break end
    local line = inbuf:sub(1, e - 1)
    inbuf = inbuf:sub(e + 1)
    n = n + 1
    if line:find('%S') then
      local ok, msg = pcall(jsonDecode, line)
      if ok and type(msg) == 'table' then handle(msg)
      else log('W', 'companion: not JSON: ' .. line:sub(1, 120)) end
      if not conn then return end   -- (handle dropped it)
    end
  end
  if #inbuf > MAX_BUF then drop('error', 'companion sent more than ' .. MAX_BUF .. ' bytes without a line end') end
end

local function writeOut()
  if #outbuf == 0 then return end
  local i, err, partial = conn:send(outbuf)
  local sent = i or partial or 0
  if sent > 0 then outbuf = outbuf:sub(sent + 1) end
  if err == 'closed' then drop('inactive', NOT_RUNNING) end
end

-- ---- API ---------------------------------------------------------------------------------------------

-- logFn(level, msg); versionFn() -> the mod's version (for the hello)
function M.init(logFn, versionFn)
  log, modVersion = logFn or log, versionFn or modVersion
  local ok, s = pcall(require, 'socket')
  if not ok or type(s) ~= 'table' or not s.tcp then
    setStatus('error', 'LuaSocket not found: no way to reach the companion')
    return
  end
  socket = s
  retryIn = 0
  setStatus('inactive', NOT_RUNNING)
end

-- the handler for one message type from the companion (one per type)
function M.on(t, fn) handlers[t] = fn end

-- to the companion, if connected (dropped otherwise: whoever sends says it again when it matters)
function M.send(msg) if phase == 'up' then queue(msg) end end

-- every frame. fields: the flight state's fields (lat, lon: BeamNG.Earth's position)
function M.update(dtReal, fields)
  if not socket then return end
  if phase == 'down' then
    retryIn = retryIn - dtReal
    if retryIn <= 0 then tryConnect() end
    if phase == 'down' then return end
  end
  if phase == 'connecting' then
    local _, w = socket.select(nil, { conn }, 0)
    if not (w and w[1]) then return end
    -- writable: connected, or refused (then it has no peer)
    if conn:getpeername() then opened() else drop('inactive', NOT_RUNNING); return end
  end
  if phase == 'hello' then
    helloIn = helloIn - dtReal
    if helloIn <= 0 then drop('error', 'no answer to hello from 127.0.0.1:' .. PORT .. ' (another program on that port?)'); return end
  end
  if phase == 'up' then
    poseIn = poseIn - dtReal
    if poseIn <= 0 and fields and fields.lat and fields.lon then
      poseIn = POSE_EVERY_S
      queue({ t = 'pose', lat = fields.lat, lon = fields.lon })
    end
  end
  writeOut()
  if conn then readLines() end
end

function M.stop() drop('inactive', 'stopped') end

function M.status() return status end
function M.connected() return phase == 'up' end

-- for the flight state (the debug page; the SYS page later)
function M.ui()
  return { state = status.state, reason = status.reason, version = peer and peer.version,
    services = peer and peer.services, port = PORT }
end

return M
