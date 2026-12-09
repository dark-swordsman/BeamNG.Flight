-- beamngFlightDev_web (development only, never released): a debug page for a browser on this machine,
-- http://127.0.0.1:51918/. GE Lua serves it with LuaSocket (the game's own UI can't reach localhost; a browser can).
-- '/' is the page (web.html next to this file), '/state.json' the live data: beamngFlight_core's flight state, its
-- parts' times per frame (frameTimes) and the dev tools' switches; '/frames.json?since=N' the frame-by-frame times
-- for the page's frame chart. Listens on 127.0.0.1 only; never blocks a frame (each client is read a little per frame).

local M = {}

local PORT = 51918
local PAGE_FILE = '/lua/ge/extensions/beamngFlightDev/web.html'
local MAX_CLIENTS = 8
local CLIENT_TIMEOUT_S = 2

local server = nil
local clients = {}   -- { sock, buf, age }

local function out(level, msg) log(level, 'beamngFlightDev', msg) end

local function snapshot()
  local core = rawget(_G, 'beamngFlight_core')
  local tools = rawget(_G, 'beamngFlightDev_tools')
  local data = { time = os.date('%H:%M:%S'), coreLoaded = core ~= nil }
  if core and core.frameTimes then data.frameTimes = core.frameTimes() end   -- (#106)
  if core and core.getState then data.state = core.getState() end
  if tools then data.tools = { infiniteFuel = tools.infiniteFuel(), cabinFilter = tools.cabinFilter() } end
  return data
end

local function reply(sock, status, ctype, body)
  sock:settimeout(1)   -- (localhost: the whole answer goes at once)
  sock:send('HTTP/1.1 ' .. status .. '\r\nContent-Type: ' .. ctype .. '\r\nContent-Length: ' .. #body ..
    '\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n' .. body)
end

local function handle(sock, request)
  local path = request:match('^GET%s+([^%s?]+)') or ''
  if path == '/' or path == '/index.html' then
    local html = readFile(PAGE_FILE)
    if html then reply(sock, '200 OK', 'text/html; charset=utf-8', html)
    else reply(sock, '500 Internal Server Error', 'text/plain', 'no ' .. PAGE_FILE) end
  elseif path == '/state.json' then
    local ok, body = pcall(jsonEncode, snapshot())
    if ok then reply(sock, '200 OK', 'application/json', body)
    else reply(sock, '500 Internal Server Error', 'text/plain', 'jsonEncode: ' .. tostring(body)) end
  elseif path == '/frames.json' then
    -- our frame times frame by frame, after frame number `since` (?since=N): the page's frame chart (#106)
    local core = rawget(_G, 'beamngFlight_core')
    local since = tonumber(request:match('^GET%s+[^%s?]*%?[^%s]*since=(%d+)') or 0)
    local ok, body = pcall(function() return jsonEncode(core and core.frames and core.frames(since) or {}) end)
    if ok then reply(sock, '200 OK', 'application/json', body)
    else reply(sock, '500 Internal Server Error', 'text/plain', 'jsonEncode: ' .. tostring(body)) end
  else
    reply(sock, '404 Not Found', 'text/plain', 'not found')
  end
end

function M.onExtensionLoaded()
  local ok, socket = pcall(require, 'socket')
  if not ok then out('E', 'web: no LuaSocket: ' .. tostring(socket)); return end
  server = socket.tcp()
  server:setoption('reuseaddr', true)
  local bound, err = server:bind('127.0.0.1', PORT)
  if bound then bound, err = server:listen(MAX_CLIENTS) end
  if not bound then
    out('E', 'web: cannot listen on 127.0.0.1:' .. PORT .. ': ' .. tostring(err))
    server:close(); server = nil
    return
  end
  server:settimeout(0)
  out('I', 'web: debug page at http://127.0.0.1:' .. PORT .. '/')
end

function M.onExtensionUnloaded()
  for _, c in ipairs(clients) do c.sock:close() end
  clients = {}
  if server then server:close(); server = nil end
end

function M.onUpdate(dtReal)
  if not server then return end
  for _ = 1, MAX_CLIENTS do
    local sock = server:accept()
    if not sock then break end
    sock:settimeout(0)
    if #clients >= MAX_CLIENTS then sock:close() else clients[#clients + 1] = { sock = sock, buf = '', age = 0 } end
  end
  for i = #clients, 1, -1 do
    local c = clients[i]
    local data, err, part = c.sock:receive(4096)
    c.buf = c.buf .. (data or part or '')
    c.age = c.age + dtReal
    local done = c.buf:find('\r\n\r\n', 1, true)
    if done then
      local ok, e = pcall(handle, c.sock, c.buf)
      if not ok then out('E', 'web: ' .. tostring(e)) end
    end
    if done or err == 'closed' or c.age > CLIENT_TIMEOUT_S then
      c.sock:close()
      table.remove(clients, i)
    end
  end
end

return M
