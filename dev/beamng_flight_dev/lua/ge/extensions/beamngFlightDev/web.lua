-- beamngFlightDev_web (development only, never released): a debug page for a browser on this machine,
-- http://127.0.0.1:51918/. GE Lua serves it with LuaSocket (the game's own UI can't reach localhost; a browser can).
-- '/' is the page (web.html next to this file), '/state.json' the live data: beamngFlight_core's flight state, its
-- parts' times per frame (frameTimes) and the dev tools' switches; '/frames.json?since=N' the frame-by-frame times
-- for the page's frame chart. Listens on 127.0.0.1 only; never blocks a frame (each client is read a little per frame).
-- '/flight' is the flight recorder's page (flight.html, #120): its recordings as charts, live while one records, and
-- record / stop. Its data: '/flights.json' (the recorder's status and the recordings, newest first),
-- '/flights/<name>.csv?from=N' (a recording from byte N on, so a live chart fetches only the new rows) and
-- '/record?on=1&rate=10&label=...' / '/record?on=0' (start / stop; answers the status).
-- The test pilot (#123) shows there too: its status rides in '/flights.json' (testpilot), '/testpilot/stop' stops it, '/testpilot/skip' skips its stage.

local M = {}

local PORT = 51918
local PAGE_FILE = '/lua/ge/extensions/beamngFlightDev/web.html'
local FLIGHT_PAGE_FILE = '/lua/ge/extensions/beamngFlightDev/flight.html'
local MAX_CHUNK = 1024 * 1024   -- PERFORMANCE: read and sent within one frame; the most of a recording one answer carries (the page asks again for the rest)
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

local function query(request)
  local q = {}
  local s = request:match('^GET%s+[^%s?]*%?([^%s]*)') or ''
  for k, v in s:gmatch('([^&=]+)=([^&]*)') do
    q[k] = v:gsub('%+', ' '):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)
  end
  return q
end

local function sendJson(sock, v)
  local ok, body = pcall(jsonEncode, v)
  if ok then reply(sock, '200 OK', 'application/json', body)
  else reply(sock, '500 Internal Server Error', 'text/plain', 'jsonEncode: ' .. tostring(body)) end
end

local function flightRoute(sock, path, request)
  local recorder = rawget(_G, 'beamngFlightDev_recorder')
  if path == '/flight' then
    local html = readFile(FLIGHT_PAGE_FILE)
    if html then reply(sock, '200 OK', 'text/html; charset=utf-8', html)
    else reply(sock, '500 Internal Server Error', 'text/plain', 'no ' .. FLIGHT_PAGE_FILE) end
    return true
  end
  if path == '/testpilot/stop' or path == '/testpilot/skip' then   -- (the test pilot's Stop / Skip on the page, #123)
    local tp = rawget(_G, 'beamngFlightDev_testpilot')
    local fn = path == '/testpilot/stop' and 'stop' or 'skip'
    sendJson(sock, { text = tp and tp[fn]() or 'beamngFlightDev_testpilot not loaded' })
    return true
  end
  if path ~= '/flights.json' and path ~= '/record' and not path:match('^/flights/') then return false end
  if not recorder then reply(sock, '503 Service Unavailable', 'text/plain', 'beamngFlightDev_recorder not loaded'); return true end
  local dir = recorder.dir()
  if path == '/flights.json' then
    local files = {}
    for _, f in ipairs(FS:findFiles(dir, '*.csv', 0, false, false) or {}) do
      local name = f:match('([^/]+)$')
      files[#files + 1] = { name = name, size = FS:fileSize(f) }
    end
    table.sort(files, function(a, b) return a.name > b.name end)
    local tp = rawget(_G, 'beamngFlightDev_testpilot')
    sendJson(sock, { status = recorder.status(), files = files, testpilot = tp and tp.status() or nil })
  elseif path == '/record' then
    local q = query(request)
    if q.on == '1' then recorder.start({ rate = tonumber(q.rate), label = q.label }) else recorder.stop() end
    sendJson(sock, recorder.status())
  else
    local name = path:match('^/flights/([%w_%-%.]+%.csv)$')
    local f = name and io.open(dir .. name, 'r')
    if not f then reply(sock, '404 Not Found', 'text/plain', 'no such recording'); return true end
    local from = tonumber(query(request).from) or 0
    f:seek('set', from)
    local body = f:read(MAX_CHUNK) or ''
    f:close()
    reply(sock, '200 OK', 'text/csv; charset=utf-8', body)
  end
  return true
end

local function handle(sock, request)
  local path = request:match('^GET%s+([^%s?]+)') or ''
  if flightRoute(sock, path, request) then return end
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
