-- beamngFlightDev_remote (development only, never released): lets a terminal drive the game, through
-- dev/remote.py. Listens for UDP on 127.0.0.1 only and answers each request to its sender. The game's UI can't reach
-- localhost (its browser cancels outside URLs: "OnBeforeResourceLoad| Resource cancel"), but GE Lua has LuaSocket.
--
-- Request: JSON {id, kind, arg}. kind: 'reload' (a GE extension), 'vreload' (an extension in the player's vehicle),
-- 'lua' (GE Lua, an expression or statements), 'vlua' (Lua in the player's vehicle, likewise), 'js' (the body of an
-- async function run in the game's UI page; what it returns comes back, dev/uitest.py). Answer: JSON {id, ok, text}. A vlua answer comes a frame or two later: the chunk is queued in the vehicle, which sends its result back
-- through queueGameEngineLua to M.vreply, and the waiting request is answered from there (or times out).
-- It runs whatever Lua it's sent: localhost only, and this mod never ships.

local M = {}

local PORT = 51917
local MAX_REPLY = 60000   -- (a UDP datagram holds ~64 KB)

local udp = nil
local deferred = nil      -- a reload of this extension itself runs after its answer is sent
local VLUA_WAIT_S = 3
local JS_WAIT_S = 20        -- (a UI test step may itself wait for something to show)
local vPending = {}       -- [n] = { ip, port, id, left (s), what }: vlua / js requests waiting for their answer
local vNext = 0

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
  elseif kind == 'vlua' then
    local v = getPlayerVehicle(0)
    if not v then return false, 'no player vehicle' end
    vNext = vNext + 1
    -- in the vehicle: compile as an expression, else as statements; run; send back JSON {ok, v} (tables as JSON,
    -- anything jsonEncode refuses as tostring)
    local chunk = string.format([[
local src, n = %q, %d
local f, err1 = loadstring('return ' .. src, 'vremote')
local err2
if not f then f, err2 = loadstring(src, 'vremote') end
local r
if not f then r = { ok = false, v = 'compile: as an expression: ' .. tostring(err1) .. '; as statements: ' .. tostring(err2) }
else
  local res = { pcall(f) }
  r = { ok = res[1], v = res[2] }
  if not res[1] then r.v = tostring(res[2]) end
end
local okE, s = pcall(jsonEncode, r)
if not okE then s = jsonEncode({ ok = r.ok, v = tostring(r.v) }) end
obj:queueGameEngineLua(string.format('beamngFlightDev_remote.vreply(%%d, %%q)', n, s))]], arg, vNext)
    v:queueLuaCommand(chunk)
    return 'pending', vNext
  end
  if kind == 'js' then
    vNext = vNext + 1
    -- the answer goes back URL-encoded: JSON's \u escapes aren't valid in a Lua string
    be:executeJS(string.format([[(async () => {
  let r
  try { const v = await (async () => { %s
  })(); r = { ok: true, v: v === undefined ? null : v } } catch (e) { r = { ok: false, v: String((e && e.message) || e) } }
  bngApi.engineLua("beamngFlightDev_remote.jsReply(%d, '" + encodeURIComponent(JSON.stringify(r)).replace(/'/g, "%%27") + "')")
})()]], arg, vNext))
    return 'pending', vNext
  end
  return false, 'unknown kind ' .. tostring(kind)
end

local function sendReply(reply, ip, port)
  local s = encode(reply)
  if #s > MAX_REPLY then s = encode({ id = reply.id, ok = reply.ok, text = s:sub(1, MAX_REPLY) .. ' (truncated)' }) end
  udp:sendto(s, ip, port)
end

-- the vehicle's answer to a vlua request (called from the vehicle through queueGameEngineLua)
function M.vreply(n, s)
  local p = vPending[n]
  if not p then return end
  vPending[n] = nil
  local ok, r = pcall(jsonDecode, s)
  if not ok or type(r) ~= 'table' then r = { ok = false, v = 'bad answer: ' .. tostring(s) } end
  if udp then sendReply({ id = p.id, ok = r.ok and true or false, text = r.v }, p.ip, p.port) end
end

-- the UI page's answer to a js request (URL-encoded JSON {ok, v})
function M.jsReply(n, enc)
  M.vreply(n, (enc:gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)))
end

local function stepVPending(dt)
  for n, p in pairs(vPending) do
    p.left = p.left - dt
    if p.left <= 0 then
      vPending[n] = nil
      if udp then sendReply({ id = p.id, ok = false, text = 'no answer from the ' .. p.what .. ' (error? see the log)' }, p.ip, p.port) end
    end
  end
end

-- ---- camera and screenshots, so an agent can look at a visual test itself --------------------------------------
-- cam(x, y, z, yawDeg, pitchDownDeg): the free camera there (switched to it); nil keeps a value. Yaw 0 = +y (north
-- in BeamNG.Earth's game frame), clockwise. camAt(dist, yawDeg, pitchDownDeg, x, y, z): dist m back from a point
-- (default: the player's vehicle), looking at it. shot(name): a JPG under <user folder>/screenshots/bnfdev/,
-- written a few frames later; returns its full path.
--   python3 dev/remote.py lua 'return beamngFlightDev_remote.camAt(60, 45, 15)'
--   python3 dev/remote.py lua 'return beamngFlightDev_remote.shot("test")'
function M.cam(x, y, z, yawDeg, pitchDownDeg)
  if not commands.isFreeCamera(0) then commands.setFreeCamera() end
  local p = core_camera.getPosition()
  core_camera.setPosition(0, vec3(x or p.x, y or p.y, z or p.z))
  if yawDeg or pitchDownDeg then
    local f = core_camera.getForward()
    local yaw = yawDeg or math.deg(math.atan2(f.x, f.y))
    local pitch = pitchDownDeg or -math.deg(math.asin(math.max(-1, math.min(1, f.z))))
    core_camera.setFreeCameraYawPitchRollDeg(yaw, pitch, 0)
  end
  return tostring(core_camera.getPosition())
end

function M.camAt(dist, yawDeg, pitchDownDeg, x, y, z)
  if not x then
    local v = getPlayerVehicle(0)
    if not v then return 'no vehicle and no point given' end
    local p = v:getPosition()
    x, y, z = p.x, p.y, p.z
  end
  dist, yawDeg, pitchDownDeg = dist or 30, yawDeg or 0, pitchDownDeg or 10
  local yaw, pitch = math.rad(yawDeg), math.rad(pitchDownDeg)
  local back = dist * math.cos(pitch)
  return M.cam(x - math.sin(yaw) * back, y - math.cos(yaw) * back, z + dist * math.sin(pitch), yawDeg, pitchDownDeg)
end

-- final(code, runwayEnd, distM, glideDeg): the free camera on that runway end's final approach, distM from the
-- threshold on the extended centre line, glideDeg up (default 3), looking along the runway
--   python3 dev/remote.py lua 'return beamngFlightDev_remote.final("KDEN", "16R", 3000)'
function M.final(code, endId, dist, glide)
  local A = beamngFlight_core and beamngFlight_core.airports()
  local api = rawget(_G, 'beamngEarth_api')
  if not (A and A.ready() and api) then return 'no airports or no BeamNG.Earth' end
  local i = A.find(code)
  if not i then return 'no airport ' .. tostring(code) end
  dist, glide = dist or 3000, glide or 3
  for _, r in ipairs(A.get(i).runways) do
    for k, e in ipairs(r.ends) do
      if e.ident == endId and e.lat then
        local o = r.ends[3 - k]
        local x1, y1 = api.toGame(e.lat, e.lon, 0)
        local x2, y2 = api.toGame(o.lat, o.lon, 0)
        local dx, dy = x2 - x1, y2 - y1
        local len = math.sqrt(dx * dx + dy * dy)
        local ux, uy = dx / len, dy / len
        local z = api.groundHeight(x1, y1) or getPlayerVehicle(0):getPosition().z
        local yaw = math.deg(math.atan2(ux, uy))
        return M.cam(x1 - ux * dist, y1 - uy * dist, z + dist * math.tan(math.rad(glide)), yaw, glide)
      end
    end
  end
  return 'no runway end ' .. tostring(endId)
end

-- lineUp(code, runwayEnd, distM): the player's plane on that runway end, distM past the threshold (default 150) on the
-- centre line, facing down the runway, parking brake on. Far away (> 3 km), it first teleports there through
-- BeamNG.Earth (api.teleport: the world loads, the player is set down somewhere near, some seconds later), then lines
-- up once the world is ready (onUpdate, given up after LINEUP_WAIT_S). How the placing works: spawn.safeTeleport(veh,
-- pos, quatFromDir(forward, up)) with the forward direction from two points along the runway in game coordinates
-- (api.toGame), the height from api.groundHeight + 1 m, as BeamNG.Earth sets down (core.lua placePlayer): the game
-- puts the vehicle's position there and doesn't lower it (+3 m left the plane 3 m up). At + 0.5 m the plane fell
-- through the world after the game was unpaused (2026-12-09; cause not pinned down: the plane's position point sits
-- 0.63 m over its wheels, and a respawned vehicle reads a huge velocity for a frame, docs/QUIRKS.md). 2 s later it
-- checks the plane isn't under the ground and logs an error if it is (while paused nothing moves yet).
--   python3 dev/remote.py lua 'return beamngFlightDev_remote.lineUp("KAPA", "17L")'
local LINEUP_WAIT_S = 60
local lineUpWait = nil   -- { code, endId, dist, left (s) } while a teleport is under way
local lineUpCheck = nil  -- { left (s), ground (z) }: the check after placing

local function runwayEnd(code, endId)
  local A = beamngFlight_core and beamngFlight_core.airports()
  if not (A and A.ready()) then return nil, 'no airports' end
  local i = A.find(code)
  if not i then return nil, 'no airport ' .. tostring(code) end
  for _, r in ipairs(A.get(i).runways) do
    for k, e in ipairs(r.ends) do
      if e.ident == endId then
        if not (e.lat and r.ends[3 - k].lat) then return nil, 'runway end ' .. endId .. ' has no coordinates' end
        return e, r.ends[3 - k]
      end
    end
  end
  return nil, 'no runway end ' .. tostring(endId)
end

local function placeOnRunway(e, o, dist)
  local api = rawget(_G, 'beamngEarth_api')
  local veh = getPlayerVehicle(0)
  if not (api and veh) then return 'no BeamNG.Earth or no vehicle' end
  local x1, y1 = api.toGame(e.lat, e.lon, 0)
  local x2, y2 = api.toGame(o.lat, o.lon, 0)
  local dx, dy = x2 - x1, y2 - y1
  local len = math.sqrt(dx * dx + dy * dy)
  local ux, uy = dx / len, dy / len
  local x, y = x1 + ux * dist, y1 + uy * dist
  local z = api.groundHeight(x, y) or be:getSurfaceHeightBelow(vec3(x, y, veh:getPosition().z + 500))
  if not z or z < -1e6 then return 'no ground height there yet: call again' end
  spawn.safeTeleport(veh, vec3(x, y, z + 1), quatFromDir(vec3(ux, uy, 0), vec3(0, 0, 1)))
  lineUpCheck = { left = 2, ground = z }
  veh:queueLuaCommand('input.event("parkingbrake", 1, 2)')
  return string.format('lined up on %s, %d m past the threshold', e.ident, dist)
end

function M.lineUp(code, endId, dist)
  dist = dist or 150
  local e, o = runwayEnd(code, endId)
  if not e then return o end
  local api = rawget(_G, 'beamngEarth_api')
  if not api then return 'no BeamNG.Earth' end
  local p = api.pose()
  local far = not (p and p.lat) or require('beamngFlight/geo').distance(p.lat, p.lon, e.lat, e.lon) > 3000
  if not far then lineUpWait = nil; return placeOnRunway(e, o, dist) end
  local ok, err = api.teleport(e.lat, e.lon, code .. ' ' .. endId)
  if not ok then return 'teleport refused: ' .. tostring(err) end
  lineUpWait = { code = code, endId = endId, dist = dist, left = LINEUP_WAIT_S, settle = 2 }
  return 'teleporting to ' .. code .. ' ' .. endId .. '; lines up when the world is loaded'
end

-- the second half of lineUp after a teleport: the world ready and the player near the runway, then 2 s to settle
local function stepLineUp(dt)
  local c = lineUpCheck
  if c then
    c.left = c.left - dt
    if c.left <= 0 then
      lineUpCheck = nil
      local veh = getPlayerVehicle(0)
      local z = veh and veh:getPosition().z
      if z and z < c.ground - 2 then out('E', string.format('remote: lineUp: the plane is %.1f m under the ground', c.ground - z))
      elseif z then out('I', string.format('remote: lineUp: on the ground (position %.1f m over it)', z - c.ground)) end
    end
  end
  local w = lineUpWait
  if not w then return end
  w.left = w.left - dt
  if w.left <= 0 then lineUpWait = nil; out('E', 'remote: lineUp gave up waiting for the teleport'); return end
  local api = rawget(_G, 'beamngEarth_api')
  local e, o = runwayEnd(w.code, w.endId)
  local p = api and api.pose()
  if not (e and api.ready() and p and p.lat) then return end
  if require('beamngFlight/geo').distance(p.lat, p.lon, e.lat, e.lon) > 3000 then return end
  w.settle = w.settle - dt
  if w.settle > 0 then return end
  lineUpWait = nil
  out('I', 'remote: ' .. placeOnRunway(e, o, w.dist))
end

-- papi(code, runwayEnd, distM, deg): the free camera distM in front of that end's PAPI bar, deg above its beam plane
-- (the units' own height), looking along the runway: exact angles for testing the boxes, e.g. deg = an aim + 1/60
--   python3 dev/remote.py lua 'return beamngFlightDev_remote.papi("KDEN", "16R", 1000, 3)'
function M.papi(code, endId, dist, deg)
  local L = package.loaded['beamngFlight/lights']
  local A = beamngFlight_core and beamngFlight_core.airports()
  local i = A and A.find(code)
  if not (L and L.papiBar and i) then return 'no lights module or no airport ' .. tostring(code) end
  local bar = L.papiBar(A.ident(i), endId)
  if not bar then return 'no PAPI built for ' .. tostring(code) .. ' ' .. tostring(endId) end
  dist, deg = dist or 1000, deg or 3
  local yaw = math.deg(math.atan2(-bar.ax, -bar.ay))
  local h = dist * math.cos(math.rad(deg))
  local out = M.cam(bar.x + bar.ax * h, bar.y + bar.ay * h, bar.z + dist * math.sin(math.rad(deg)), yaw, deg)
  local aims = {}
  for _, a in ipairs(bar.aims) do aims[#aims + 1] = string.format('%.3f', a) end
  return out .. ' aims ' .. table.concat(aims, ' ')
end

-- scaleTest(dist, minScale, maxScale, periodS): a bright halo (the PAPI shape, white) dist m ahead of the camera, its
-- scale going linearly min -> max -> min every periodS, to see whether a live scale change shows (2026-12-06, #58).
-- scaleTest(false) hides it. The halo is reused (never deleted: QUIRKS).
--   python3 dev/remote.py lua 'return beamngFlightDev_remote.scaleTest(500, 1.6, 16, 2)'
local scaleT = nil   -- { obj, min, max, period, t }
function M.scaleTest(dist, minS, maxS, period)
  local o = scaleT and scaleT.obj or rawget(_G, 'bnfScaleTestObj')
  if dist == false then
    if o then o.hidden = true end
    if scaleT then scaleT.on = false end
    return 'off'
  end
  if not o then
    o = createObject('TSStatic')
    o:setField('shapeName', 0, '/art/shapes/beamng_flight/halo_papi.dae')
    o:setField('collisionType', 0, 'None')
    o.canSave = false
    o:registerObject('')
    rawset(_G, 'bnfScaleTestObj', o)
  end
  local p = core_camera.getPosition() + core_camera.getForward() * (dist or 500)
  o:setPosition(p)
  o:setField('instanceColor', 0, '1 1 1 1'); o:updateInstanceRenderData()
  o.hidden = false
  scaleT = { obj = o, min = minS or 1.6, max = maxS or 16, period = period or 2, t = 0, on = true }
  return tostring(p)
end

local function stepScaleTest(dt)
  if not (scaleT and scaleT.on) then return end
  scaleT.t = (scaleT.t + dt) % scaleT.period
  local u = scaleT.t / scaleT.period
  local tri = u < 0.5 and u * 2 or 2 - u * 2          -- 0 -> 1 -> 0, linear
  local s = scaleT.min + (scaleT.max - scaleT.min) * tri
  scaleT.obj.scale = vec3(s, s, s)
end

local shotN = 0
function M.shot(name)
  shotN = shotN + 1
  local rel = 'screenshots/bnfdev/' .. (name or 'shot') .. '_' .. os.date('%H%M%S') .. '_' .. shotN
  local id = require('screenshot').createScreenshotTracked({ filename = rel, writeJPG = true, superSampling = 1 })
  if not id or id == 0 then return 'screenshot failed' end
  return (FS:getUserPath() .. rel .. '.jpg'):gsub('\\', '/')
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

function M.onUpdate(dtReal)
  pcall(stepScaleTest, dtReal or 0)
  local lok, lerr = pcall(stepLineUp, dtReal or 0)
  if not lok then lineUpWait = nil; out('E', 'remote: lineUp: ' .. tostring(lerr)) end
  pcall(stepVPending, dtReal or 0)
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
      out('I', string.format('remote: %s %s -> %s', tostring(req.kind), tostring(req.arg):sub(1, 80),
        ok == 'pending' and 'queued' or ok and 'ok' or 'failed'))
      if ok == 'pending' then vPending[text] = { ip = ip, port = port, id = req.id,
        left = req.kind == 'js' and JS_WAIT_S or VLUA_WAIT_S, what = req.kind == 'js' and 'UI page' or 'vehicle' }
      else reply = { id = req.id, ok = ok, text = text } end
    end
    if reply then sendReply(reply, ip, port) end
  end
end

return M
