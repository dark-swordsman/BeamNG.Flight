-- beamngFlightDev_remote (development only, never released): lets a terminal drive the game, through
-- dev/remote.py. Listens for UDP on 127.0.0.1 only and answers each request to its sender. The game's UI can't reach
-- localhost (its browser cancels outside URLs: "OnBeforeResourceLoad| Resource cancel"), but GE Lua has LuaSocket.
--
-- Request: JSON {id, kind, arg}. kind: 'reload' (a GE extension), 'vreload' (an extension in the player's vehicle),
-- 'lua' (GE Lua, an expression or statements). Answer: JSON {id, ok, text}.
-- It runs whatever Lua it's sent: localhost only, and this mod never ships.

local M = {}

local PORT = 51917
local MAX_REPLY = 60000   -- (a UDP datagram holds ~64 KB)

local udp = nil
local deferred = nil      -- a reload of this extension itself runs after its answer is sent

local function out(level, msg) log(level, 'beamngFlightDev', msg) end

local function encode(v)
  local ok, s = pcall(jsonEncode, v)
  if ok then return s end
  return jsonEncode(tostring(v))
end

local function run(req)
  local kind, arg = req.kind, req.arg
  if type(arg) ~= 'string' then return false, 'arg must be a string' end
  if kind == 'reload' then
    if arg == 'beamngFlightDev_remote' then deferred = arg; return true, arg .. ' reloading' end
    extensions.reload(arg)
    local ok = extensions.isExtensionLoaded(arg)
    return ok, ok and (arg .. ' reloaded') or (arg .. ' did not load again: see the log')
  elseif kind == 'vreload' then
    local v = getPlayerVehicle(0)
    if not v then return false, 'no player vehicle' end
    v:queueLuaCommand(string.format('extensions.reload(%q)', arg))
    return true, arg .. ' reloaded in vehicle ' .. tostring(v:getID()) .. ' (errors: see the log)'
  elseif kind == 'lua' then
    local f, err = loadstring('return ' .. arg, 'remote')
    if not f then f, err = loadstring(arg, 'remote') end
    if not f then return false, 'compile: ' .. tostring(err) end
    local res = { pcall(f) }
    if not res[1] then return false, tostring(res[2]) end
    return true, res[2]
  end
  return false, 'unknown kind ' .. tostring(kind)
end

function M.onExtensionLoaded()
  local ok, socket = pcall(require, 'socket')
  if not ok then out('E', 'remote: no LuaSocket: ' .. tostring(socket)); return end
  udp = socket.udp()
  local bound, err = udp:setsockname('127.0.0.1', PORT)
  if not bound then
    out('E', 'remote: cannot listen on 127.0.0.1:' .. PORT .. ': ' .. tostring(err))
    udp:close(); udp = nil
    return
  end
  udp:settimeout(0)
  out('I', 'remote: listening on 127.0.0.1:' .. PORT)
end

function M.onExtensionUnloaded()
  if udp then udp:close(); udp = nil end
end

function M.onUpdate()
  if deferred then local n = deferred; deferred = nil; extensions.reload(n); return end
  if not udp then return end
  for _ = 1, 10 do   -- (a few per frame at most)
    local msg, ip, port = udp:receivefrom()
    if not msg then return end
    local okDec, req = pcall(jsonDecode, msg)
    local reply
    if not okDec or type(req) ~= 'table' then
      reply = { ok = false, text = 'bad request (JSON {id, kind, arg})' }
    else
      local okRun, ok, text = pcall(run, req)
      if not okRun then ok, text = false, tostring(ok) end
      reply = { id = req.id, ok = ok, text = text }
      out('I', string.format('remote: %s %s -> %s', tostring(req.kind), tostring(req.arg):sub(1, 80),
        ok and 'ok' or 'failed'))
    end
    local s = encode(reply)
    if #s > MAX_REPLY then s = encode({ id = reply.id, ok = reply.ok, text = s:sub(1, MAX_REPLY) .. ' (truncated)' }) end
    udp:sendto(s, ip, port)
  end
end

return M
