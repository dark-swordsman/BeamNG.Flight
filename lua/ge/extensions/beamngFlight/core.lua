-- beamngFlight_core: builds the flight state every frame from the sources in sources/ and sends it to the UI
-- (docs/ARCHITECTURE.md). Also tracks the player's vehicle and whether it is a plane: a vehicle with the stock
-- airplaneSurfaces controller, or one with a plane profile (planes/<model>.lua).

local M = {}

local TAG = 'beamngFlight'
local LOADED_AT = os.date('%H:%M:%S')   -- (shown on the PFD: tells whether this Lua is the current code)
local SOURCE_DIR = '/lua/ge/extensions/beamngFlight/sources/'
package.loaded['beamngFlight/fields'] = nil   -- (reloading this extension picks up edits to fields.lua too)
local FIELDS = require('beamngFlight/fields')
package.loaded['beamngFlight/autopilot'] = nil
local autopilot = require('beamngFlight/autopilot')
package.loaded['beamngFlight/geo'] = nil
package.loaded['beamngFlight/map'] = nil
local map = require('beamngFlight/map')
package.loaded['beamngFlight/airports'] = nil
local airports = require('beamngFlight/airports')
package.loaded['beamngFlight/direct'] = nil
local direct = require('beamngFlight/direct')

-- Which source gives each field: the first one in the list that is ok and has the field this frame. Swapping how a
-- value is obtained means adding a source and changing its line here.
local ROUTES = {
  ias     = { 'probe' },
  tas     = { 'probe' },
  gs      = { 'probe', 'world' },
  vs      = { 'probe', 'earth', 'world' },
  alt     = { 'earth', 'world' },
  heading = { 'earth', 'probe', 'world' },
  track   = { 'earth', 'world' },
  pitch   = { 'probe' },
  roll    = { 'probe' },
  aoa     = { 'probe' },
  slip    = { 'probe' },
  g       = { 'probe' },
  lat     = { 'earth' },
  lon     = { 'earth' },
}

local UI_EVENT = 'BeamNGFlightState'
local UI_SEND_S = 1 / 30
local UI_AIRPORTS_EVENT = 'BeamNGFlightAirports'   -- the nearest list, about once a second (bigger, changes slowly)
local UI_AIRPORTS_S = 1
local UI_INFO_EVENT = 'BeamNGFlightAirportInfo'   -- one airport in full, when the MFD asks (airport('info', code))
local UI_MAP_EVENT = 'BeamNGFlightMap'   -- the airports and runways around a point, when the MFD's map asks
local LIGHT_EVERY_S = 1     -- how often to ask the game whether it's day or night (for the UI's Auto theme)
local PANEL_TIMEOUT_S = 6   -- a panel that hasn't said hello for this long is gone
local DETECT_RETRY_S = 2    -- ask a vehicle again whether it is a plane when it hasn't answered

local sources = {}          -- in load order: { mod, ctx, status = { state, reason }, out }
local byId = {}
local shared = { veh = nil, vehId = nil, plane = nil, model = nil }
local detectIn = 0
local panelFor = 0
local sendIn = 0
local airportsIn = 0
local airportsMsg = nil   -- the last airport command's error, shown once in the panel
local state = nil
local lastErr = nil
local lastDirectErr = nil
local lightIn = 0
local light = nil           -- 'day' / 'night' from the game's lighting, nil when it can't tell (no TimeOfDay)

local function log(level, msg) _G.log(level, TAG, msg) end

local function setStatus(s, st, reason)
  local cur = s.status
  if cur.state == st and cur.reason == reason then return end
  cur.state, cur.reason = st, reason
  log(st == 'error' and 'E' or 'I', 'source ' .. s.mod.id .. ': ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

-- run a source function in pcall; on error the source shows 'error' with the message (and is tried again next frame)
local function call(s, name, ...)
  local f = s.mod[name]
  if type(f) ~= 'function' then return true end
  -- (results passed straight through: a table + unpack would drop the reason after a nil)
  return (function(ok, ...)
    if not ok then setStatus(s, 'error', name .. ': ' .. tostring((...))); return false end
    return true, ...
  end)(pcall(f, ...))
end

local function makeCtx(s)
  local ctx = setmetatable({}, { __index = shared })
  function ctx.log(msg) log('I', s.mod.id .. ': ' .. tostring(msg)) end
  return ctx
end

local function loadSources()
  sources, byId = {}, {}
  local files = FS:findFiles(SOURCE_DIR, '*.lua', 0, true, false) or {}
  table.sort(files)
  for _, path in ipairs(files) do
    local modName = path:gsub('^/lua/ge/extensions/', ''):gsub('%.lua$', '')
    package.loaded[modName] = nil   -- (a GE Lua reload picks up edits)
    local ok, mod = pcall(require, modName)
    if not ok or type(mod) ~= 'table' or type(mod.id) ~= 'string' or type(mod.read) ~= 'function' then
      log('E', 'source ' .. path .. ' did not load: ' .. (ok and 'no id or read()' or tostring(mod)))
    elseif byId[mod.id] then
      log('E', 'duplicate source id ' .. mod.id .. ' in ' .. path .. '; skipped')
    else
      local s = { mod = mod, status = {} }
      s.ctx = makeCtx(s)
      sources[#sources + 1] = s
      byId[mod.id] = s
    end
  end
  for field, list in pairs(ROUTES) do
    if not FIELDS[field] then log('E', 'route for unknown field ' .. field) end
    for _, id in ipairs(list) do
      if not byId[id] then log('W', 'route ' .. field .. ' names source ' .. id .. ', which is not loaded') end
    end
  end
  log('I', 'loaded ' .. #sources .. ' source(s)')
end

local function vehicleChanged()
  for _, s in ipairs(sources) do call(s, 'onVehicle', s.ctx) end
  local ok, err = pcall(autopilot.vehicleChanged, shared)
  if not ok then log('E', 'autopilot.vehicleChanged: ' .. tostring(err)) end
end

-- ask the player's vehicle whether it is a plane; the answer comes back as vehicleInfo
local function detect(veh)
  veh:queueLuaCommand([[
    obj:queueGameEngineLua(string.format('if beamngFlight_core then beamngFlight_core.vehicleInfo(%d, %s) end',
      obj:getID(), tostring(controller.getController('airplaneSurfaces') ~= nil)))
  ]])
end

local function trackVehicle(dt)
  local veh = getPlayerVehicle(0)
  local id = veh and veh:getID() or nil
  if id ~= shared.vehId then
    shared.veh, shared.vehId, shared.plane, shared.model = veh, id, nil, veh and veh:getJBeamFilename() or nil
    detectIn = 0
    if not veh then log('I', 'no player vehicle') end
    vehicleChanged()
  end
  shared.veh = veh
  shared.paused = simTimeAuthority and simTimeAuthority.getPause and simTimeAuthority.getPause() == true or false
  if veh and shared.plane == nil then
    detectIn = detectIn - dt
    if detectIn <= 0 then detectIn = DETECT_RETRY_S; detect(veh) end
  end
end

local function buildState(dt)
  for _, s in ipairs(sources) do
    s.out = nil
    local ok, out, reason = call(s, 'read', s.ctx, dt)
    if ok then
      if type(out) == 'table' then s.out = out; setStatus(s, 'ok', nil)
      else setStatus(s, 'inactive', reason and tostring(reason) or 'no data') end
    end
  end
  local fields, from = {}, {}
  for field, list in pairs(ROUTES) do
    for _, id in ipairs(list) do
      local s = byId[id]
      local v = s and s.out and s.out[field]
      if type(v) == 'number' and v == v then fields[field], from[field] = v, id; break end
    end
  end
  local list = {}
  for i, s in ipairs(sources) do
    list[i] = { id = s.mod.id, name = s.mod.name or s.mod.id, state = s.status.state, reason = s.status.reason }
  end
  return { plane = shared.plane, vehId = shared.vehId, model = shared.model, fields = fields, from = from,
    sources = list, luaLoadedAt = LOADED_AT }
end

-- ---- called from outside ----------------------------------------------------------------------------

-- the latest flight state (nil before the first frame); for consumers in GE
function M.getState() return state end

-- the airport database (beamngFlight/airports.lua); for consumers in GE
function M.airports() return airports end

-- a plane profile for this jbeam model (planes/<model>.lua): a plane we know, whatever controller it flies with
local function hasProfile(model)
  return type(model) == 'string' and model:match('^[%w_%-]+$') ~= nil and
    FS:fileExists('/lua/ge/extensions/beamngFlight/planes/' .. model .. '.lua')
end

-- the vehicle VM's answer to detect(): a plane has the stock airplaneSurfaces controller, or a profile of ours (plane
-- mods with their own controls: the profile's `controls` says how to fly them)
function M.vehicleInfo(id, isPlane)
  if id ~= shared.vehId then return end
  local was = shared.plane
  shared.plane = isPlane == true or hasProfile(shared.model)
  if was ~= shared.plane then
    local veh = be:getObjectByID(id)
    log('I', string.format('player vehicle %d (%s): %s', id, veh and veh:getJBeamFilename() or '?',
      shared.plane and 'plane' or 'not a plane'))
    vehicleChanged()
  end
end

-- autopilot commands from the panel and the key bindings (lua/ge/extensions/core/input/actions/beamngFlight.json)
function M.ap(cmd, arg)
  local ok, err = pcall(autopilot.command, cmd, arg, shared, state)
  if not ok then log('E', 'autopilot ' .. tostring(cmd) .. ': ' .. tostring(err)) end
end

local function sendAirports()
  local ok, list = pcall(direct.list)
  if not ok then log('E', 'direct.list: ' .. tostring(list)); return end
  list.msg, airportsMsg = airportsMsg, nil
  guihooks.trigger(UI_AIRPORTS_EVENT, list)
end

-- airport commands from the panel (beamngFlight/direct.lua): 'dto' code, 'clear', 'showAll' true / false, 'hdg' (the
-- heading bug to the direct-to bearing), 'info' code (answered with UI_INFO_EVENT: the airport, or { code, error })
function M.airport(cmd, arg)
  if cmd == 'info' then
    local ok, a, err = pcall(direct.info, arg)
    if not ok then log('E', 'airport info: ' .. tostring(a)); a, err = nil, tostring(a) end
    guihooks.trigger(UI_INFO_EVENT, a or { code = tostring(arg), error = err })
    return
  end
  if cmd == 'hdg' then
    local dto = state and state.dto
    if dto and dto.brg then M.ap('hdgSet', dto.brg) end
    return
  end
  local ok, err = pcall(direct.command, cmd, arg)
  if not ok then log('E', 'airport ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  if ok then airportsMsg = err else airportsMsg = tostring(err) end   -- (err: direct.command's message, nil when fine)
  airportsIn = 0   -- (the panel sees the change at once)
end

-- the MFD's map: airports and runways within radius m of lat / lon (beamngFlight/map.lua), answered with UI_MAP_EVENT
function M.map(lat, lon, radius)
  lat, lon, radius = tonumber(lat), tonumber(lon), tonumber(radius)
  if not (lat and lon and radius) then return end
  if not airports.ready() then guihooks.trigger(UI_MAP_EVENT, { error = 'airports not loaded' }); return end
  local t0 = os.clock()
  local ok, view = pcall(map.view, airports, lat, lon, math.min(radius, 1000000), direct.filter)
  if not ok then log('E', 'map: ' .. tostring(view)); view = { error = tostring(view) } end
  local ms = (os.clock() - t0) * 1000
  if ms > 20 then log('W', string.format('map: %d airports in %.0f ms', view.ident and #view.ident or 0, ms)) end
  guihooks.trigger(UI_MAP_EVENT, view)
end

-- from the vehicle-side autopilot (beamngFlight_ap)
function M.apReport(vehId, kind, msg)
  local ok, err = pcall(autopilot.report, vehId, kind, msg, shared)
  if not ok then log('E', 'autopilot.report: ' .. tostring(err)) end
end

-- data for a source from elsewhere (the vehicle VM): passed to its receive()
function M.sourceData(id, ...)
  local s = byId[id]
  if s then call(s, 'receive', ...) end
end

-- the UI panel announces itself every few seconds while it's open
function M.hello(open)
  panelFor = open == false and 0 or PANEL_TIMEOUT_S
end

-- day or night by the game's lighting (core_environment.getLightState, game 0.40; BeamNG.Earth sets the time of day
-- to the real sun): nil where it doesn't exist or has no TimeOfDay (the main menu)
local function readLight()
  local env = rawget(_G, 'core_environment')
  if not (env and env.getLightState) then return nil end
  local ls = env.getLightState()
  if type(ls) ~= 'table' or ls.isNight == nil then return nil end
  return ls.isNight and 'night' or 'day'
end

-- ---- extension hooks ----------------------------------------------------------------------------------

function M.onExtensionLoaded()
  log('I', 'loaded')
  autopilot.init(function(level, msg) log(level, msg) end)
  loadSources()
  local ok, err = pcall(airports.init, function(level, msg) log(level, msg) end)
  if not ok then log('E', 'airports.init: ' .. tostring(err)) end
  direct.init(function(level, msg) log(level, msg) end, airports)
end

-- A vehicle spawned under an id we know: choosing another vehicle in the menu replaces the player's vehicle in place
-- (same id), and Ctrl+R respawns it. Treat it as a new vehicle.
function M.onVehicleSpawned(vid)
  if vid ~= shared.vehId then return end
  log('I', 'player vehicle ' .. tostring(vid) .. ' respawned or replaced; checking it again')
  shared.vehId = nil   -- (trackVehicle sees a change next frame)
end

function M.onExtensionUnloaded()
  pcall(autopilot.stop, shared)
  for _, s in ipairs(sources) do call(s, 'stop', s.ctx) end
end

function M.onUpdate(dtReal)
  local ok, err = pcall(function()
    trackVehicle(dtReal)
    state = buildState(dtReal)
    autopilot.update(dtReal, shared, state)
    state.ap = autopilot.ui()
  end)
  -- (a part of its own: a broken airport loader never stops the flight state)
  local aok, aerr = pcall(airports.update)
  if not aok then log('E', 'airports.update: ' .. tostring(aerr)) end
  lightIn = lightIn - dtReal
  if lightIn <= 0 then
    lightIn = LIGHT_EVERY_S
    local lok, l = pcall(readLight)
    if not lok and light ~= 'error' then log('E', 'light state: ' .. tostring(l)) end   -- (once)
    light = lok and l or (not lok and 'error') or nil
  end
  if state then
    state.light = light ~= 'error' and light or nil
    state.airports = airports.status()
    local dok, dto = pcall(function() direct.update(dtReal, state); return direct.ui(state) end)
    if not dok and tostring(dto) ~= lastDirectErr then log('E', 'direct: ' .. tostring(dto)) end   -- (once per message)
    state.dto, lastDirectErr = dok and dto or nil, not dok and tostring(dto) or nil
  end
  if not ok and tostring(err) ~= lastErr then log('E', 'update failed: ' .. tostring(err)) end   -- (once per message)
  lastErr = not ok and tostring(err) or nil

  panelFor = panelFor - dtReal
  sendIn = sendIn - dtReal
  if panelFor > 0 and sendIn <= 0 and state then
    sendIn = UI_SEND_S
    guihooks.trigger(UI_EVENT, state)
  end
  airportsIn = airportsIn - dtReal
  if panelFor > 0 and airportsIn <= 0 then airportsIn = UI_AIRPORTS_S; sendAirports() end
end

return M
