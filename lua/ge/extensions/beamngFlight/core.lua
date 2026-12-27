-- beamngFlight_core: builds the flight state every frame from the sources in sources/ and sends it to the UI
-- (docs/ARCHITECTURE.md). Also tracks the player's vehicle and whether it's a plane whose controls we know
-- (shared.plane): one with the stock airplaneSurfaces controller, or with a plane profile (planes/<model>.lua). The
-- instruments work in any vehicle; only the autopilot needs that (#169).

local M = {}

local TAG = 'beamngFlight'
local LOADED_AT = os.date('%H:%M:%S')   -- (shown on the PFD: tells whether this Lua is the current code)
local SOURCE_DIR = '/lua/ge/extensions/beamngFlight/sources/'
-- (first: other modules require these two, and must get the reloaded ones)
package.loaded['beamngFlight/frametime'] = nil
local frametime = require('beamngFlight/frametime')   -- every part of a frame run safely and timed (#106)
package.loaded['beamngFlight/scheduler'] = nil
local scheduler = require('beamngFlight/scheduler')   -- background jobs by deadline, one budget per frame (#106)
package.loaded['beamngFlight/fields'] = nil   -- (reloading this extension picks up edits to fields.lua too)
local FIELDS = require('beamngFlight/fields')
package.loaded['beamngFlight/autopilot'] = nil
local autopilot = require('beamngFlight/autopilot')
package.loaded['beamngFlight/geo'] = nil
package.loaded['beamngFlight/map'] = nil
local map = require('beamngFlight/map')
package.loaded['beamngFlight/tiles'] = nil
local tiles = require('beamngFlight/tiles')
package.loaded['beamngFlight/terrain'] = nil
local terrain = require('beamngFlight/terrain')
package.loaded['beamngFlight/airports'] = nil
local airports = require('beamngFlight/airports')
package.loaded['beamngFlight/direct'] = nil
local direct = require('beamngFlight/direct')
package.loaded['beamngFlight/planfiles'] = nil   -- (required by nav: reloading picks up edits to it)
package.loaded['beamngFlight/nav'] = nil
local nav = require('beamngFlight/nav')
package.loaded['beamngFlight/settings'] = nil
local settings = require('beamngFlight/settings')
package.loaded['beamngFlight/clock'] = nil
local clock = require('beamngFlight/clock')
package.loaded['beamngFlight/lights'] = nil
local lights = require('beamngFlight/lights')
package.loaded['beamngFlight/layout'] = nil
local layout = require('beamngFlight/layout')   -- the "BeamNG.Flight" UI layout, made once (#74)
package.loaded['beamngFlight/fuel'] = nil
local fuel = require('beamngFlight/fuel')       -- infinite fuel (SYS DEBUG)
package.loaded['beamngFlight/cabin'] = nil
local cabin = require('beamngFlight/cabin')     -- cabin sound filter (SYS DEBUG)
package.loaded['beamngFlight/radio'] = nil
local radio = require('beamngFlight/radio')     -- stations, reception, COM receivers (#97)
package.loaded['beamngFlight/klatt'] = nil
package.loaded['beamngFlight/data/pronounce'] = nil
package.loaded['beamngFlight/speechtext'] = nil
package.loaded['beamngFlight/speech'] = nil
local speech = require('beamngFlight/speech')   -- the radio's voice, rendered here, played by the UI (#95)
package.loaded['beamngFlight/companion'] = nil
local companion = require('beamngFlight/companion')   -- the link to our companion add-on (#107)
package.loaded['beamngFlight/metar'] = nil
local metar = require('beamngFlight/metar')     -- real METARs around the plane, through the companion (#107)
package.loaded['beamngFlight/net'] = nil
local net = require('beamngFlight/net')         -- the flight network: other players, through the companion (#151)
package.loaded['beamngFlight/magvar'] = nil
package.loaded['beamngFlight/atis'] = nil
local atis = require('beamngFlight/atis')       -- weather stations' messages from the METARs (#61)

-- Which source gives each field: the first one in the list that is ok and has the field this frame. Swapping how a
-- value is obtained means adding a source and changing its line here.
local ROUTES = {
  ias     = { 'probe' },
  tas     = { 'probe' },
  gs      = { 'probe', 'world' },
  vs      = { 'earth', 'probe', 'world' },   -- (earth: the true VS over the curved Earth, sources/earth.lua)
  vsCurv  = { 'earth' },
  alt     = { 'earth', 'world' },
  agl     = { 'earth' },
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
local UI_TILES_EVENT = 'BeamNGFlightTiles'   -- the base map's tiles that are there (tiles.lua), when the map asks
local UI_TERRAIN_EVENT = 'BeamNGFlightTerrain'   -- ground elevations round the plane (terrain.lua), when the map asks
local UI_PLAN_EVENT = 'BeamNGFlightPlan'   -- the flight plan (nav.plan), when it changes
local UI_CATALOG_EVENT = 'BeamNGFlightPlans'   -- the saved plans (nav.catalog), when the MFD asks or they change
local UI_SETTINGS_EVENT = 'BeamNGFlightSettings'   -- the user's settings and the versions (SYS page), when asked
local UI_LAYOUTS_EVENT = 'BeamNGFlightLayouts'     -- the UI layouts for the Getting Started panel, when asked
local UI_PLANES_EVENT = 'BeamNGFlightPlanes'       -- the planes to start with, for the Getting Started panel, when asked
local UI_RADIO_EVENT = 'BeamNGFlightRadio'         -- the radios and what they hear (radio.lua), when it changes
local UI_SPEECH_EVENT = 'BeamNGFlightSpeech'       -- one spoken item's samples (speech.lua), when the UI asked for it
local UI_VOICE_EVENT = 'BeamNGFlightVoice'         -- other players' voice frames (net.lua, #155), each frame they come
local VERSION_FILE = '/lua/ge/extensions/beamngFlight/data/version.txt'   -- written into the release zip only
local UI_PLAN_S = 5         -- and this often anyway (a UI that just opened)
local LIGHT_EVERY_S = 1     -- how often to ask the game whether it's day or night (for the UI's Auto theme)
local PANEL_TIMEOUT_S = 6   -- a panel that hasn't said hello for this long is gone
local raZero              -- (defined with buildState)
local DETECT_RETRY_S = 2    -- ask a vehicle again about its controls when it hasn't answered
local RA_ZERO_MAX_M = 10    -- the radar altimeter's zero is taken only parked: this low, this slow
local RA_ZERO_MAX_SPEED = 0.5   -- m/s, ground and vertical speed

local sources = {}          -- in load order: { mod, ctx, status = { state, reason }, out }
local byId = {}
local shared = { veh = nil, vehId = nil, plane = nil, model = nil }
local detectIn = 0
local panelFor = 0
local sendIn = 0
local airportsIn = 0
local airportsMsg = nil   -- the last airport command's error, shown once in the panel
local state = nil
local lightIn = 0
local planIn, planSent = 0, -1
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
  ok, err = pcall(nav.vehicleChanged)
  if not ok then log('E', 'nav.vehicleChanged: ' .. tostring(err)) end
end

-- ask the player's vehicle whether it has the stock plane controls; the answer comes back as vehicleInfo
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

-- The radar altimeter's zero for the player's plane model: how far its position (agl's point) is above the bottom
-- of the wheels, in m; nil when not set. Kept in the user's settings (settings.lua), one per jbeam model, and set by
-- hand, parked (M.raZero).
-- LATER: set it automatically the first time a plane without one sits still on its wheels (or from the plane's lowest
-- node, probe side, which would also follow pitch and the gear); manual for now: reliable and costs nothing.
local function raZeroKey() return shared.model and ('raZero_' .. shared.model:gsub('[^%w_]', '_')) or nil end
raZero = function()
  local key = raZeroKey()
  local v = key and settings.get()[key]
  return type(v) == 'number' and v or nil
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
  -- the radar altitude: agl from the plane's zero (raZero), so it reads 0 on the wheels as a real one is set to
  local zero = raZero()
  if fields.agl then fields.ra = fields.agl - (zero or 0) end
  -- the vehicle's position in the game's own coordinates (m), for the DEBUG page: far from the map's origin the
  -- physics loses precision and shakes (docs/QUIRKS.md). Not a flight field: nothing flies by it.
  local world = nil
  if shared.veh then
    local p = shared.veh:getPosition()
    world = { x = p.x, y = p.y, z = p.z }
  end
  return { plane = shared.plane, vehId = shared.vehId, model = shared.model, fields = fields, from = from,
    sources = list, luaLoadedAt = LOADED_AT, raZero = zero, world = world }
end

-- ---- called from outside ----------------------------------------------------------------------------

-- the latest flight state (nil before the first frame); for consumers in GE
function M.getState() return state end

-- the parts' times per frame over the last second (frametime.lua; the dev page shows them)
function M.frameTimes()
  local r = frametime.report()
  r.jobs = scheduler.report()
  return r
end
-- and frame by frame, those after frame number since (the dev page's chart)
function M.frames(since) return frametime.frames(since) end

-- the airport database (beamngFlight/airports.lua); for consumers in GE
function M.airports() return airports end

-- a plane profile for this jbeam model (planes/<model>.lua): a plane we know, whatever controller it flies with
local function hasProfile(model)
  return type(model) == 'string' and model:match('^[%w_%-]+$') ~= nil and
    FS:fileExists('/lua/ge/extensions/beamngFlight/planes/' .. model .. '.lua')
end

-- the vehicle VM's answer to detect(): a plane we can fly has the stock airplaneSurfaces controller, or a profile of ours (plane
-- mods with their own controls: the profile's `controls` says how to fly them)
function M.vehicleInfo(id, isPlane)
  if id ~= shared.vehId then return end
  local was = shared.plane
  shared.plane = isPlane == true or hasProfile(shared.model)
  if was ~= shared.plane then
    local veh = be:getObjectByID(id)
    log('I', string.format('player vehicle %d (%s): %s', id, veh and veh:getJBeamFilename() or '?',
      shared.plane and 'plane'
        or 'controls not known (no airplaneSurfaces, no profile): instruments only, no autopilot'))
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

-- "39.57N 104.85W", "N39.57 W104.85", "39.57,-104.85", "39.57 -104.85": lat, lon (degrees) or nil
local function parseLatLon(str)
  local s = tostring(str or ''):upper()
  local h1, a, h1b, h2, b, h2b = s:match('^%s*([NS]?)%s*(%-?[%d%.]+)%s*([NS]?)[%s,]+([EW]?)%s*(%-?[%d%.]+)%s*([EW]?)%s*$')
  local lat, lon = tonumber(a), tonumber(b)
  if not (lat and lon) then return nil end
  if (h1 .. h1b) == 'S' then lat = -math.abs(lat) end
  if (h2 .. h2b) == 'W' then lon = -math.abs(lon) end
  if math.abs(lat) > 90 or math.abs(lon) > 180 then return nil end
  return lat, lon
end

-- a waypoint from what the pilot typed: an airport (ident, ICAO, IATA, GPS code), else a lat / lon
local function findWaypoint(code)
  local i = airports.ready() and airports.find(tostring(code or ''))
  if i then return airports.get(i) end
  local lat, lon = parseLatLon(code)
  if lat then return nav.userWaypoint(lat, lon) end
end

-- airport commands from the panel (beamngFlight/direct.lua): 'dto' code (an airport, or a lat / lon: a map pick), 'clear', 'showAll' true / false, 'hdg' (the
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
  if cmd == 'dto' and not (airports.ready() and airports.find(tostring(arg or ''))) then
    local lat, lon = parseLatLon(arg)
    if lat then
      local ok, err = pcall(nav.directTo, nav.userWaypoint(lat, lon), state and state.fields)
      if not ok then log('E', 'airport dto: ' .. tostring(err)) end
      airportsMsg, airportsIn = ok and err or tostring(err), 0
      return
    end
  end
  local ok, err = pcall(direct.command, cmd, arg, state)
  if not ok then log('E', 'airport ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  if ok then airportsMsg = err else airportsMsg = tostring(err) end   -- (err: direct.command's message, nil when fine)
  airportsIn = 0   -- (the panel sees the change at once)
end

-- flight plan commands from the MFD (beamngFlight/nav.lua): 'add' code [index] (an airport or a lat / lon; at the
-- end by default), 'remove' i, 'up' i, 'down' i, 'activate' i (the leg to waypoint i), 'dto' i (direct to waypoint
-- i), 'activatePlan' (the leg nearest ahead of the plane), 'clear', 'invert'; the catalog: 'catalog' (send it),
-- 'save' name, 'load' file, 'loadInverted' file, 'deletePlan' file (a catalog entry's file; each answered with the
-- catalog). Errors and confirmations show in the MFD's message line.
function M.fpl(cmd, a, b)
  local ok, err = pcall(function()
    local pos = state and state.fields
    local i = tonumber(a)
    if cmd == 'add' then
      local w = findWaypoint(a)
      if not w then return 'no airport or position ' .. tostring(a) end
      return nav.insert(w, tonumber(b))
    elseif cmd == 'remove' then return nav.remove(i)
    elseif cmd == 'up' then return nav.move(i, -1)
    elseif cmd == 'down' then return nav.move(i, 1)
    elseif cmd == 'activate' then return nav.activateLeg(i)
    elseif cmd == 'dto' then
      local w = nav.plan().waypoints[i]
      if not w then return 'no waypoint ' .. tostring(a) end
      return nav.directTo(w, pos)
    elseif cmd == 'activatePlan' then
      if not (pos and pos.lat) then return 'no position' end
      return nav.activateNearest(pos)
    elseif cmd == 'catalog' or cmd == 'save' or cmd == 'load' or cmd == 'loadInverted' or cmd == 'deletePlan' then
      local r
      if cmd == 'save' then r = nav.savePlan(a)
      elseif cmd == 'load' or cmd == 'loadInverted' then r = nav.loadPlan(a, cmd == 'loadInverted', pos)
      elseif cmd == 'deletePlan' then r = nav.deletePlan(a) end
      guihooks.trigger(UI_CATALOG_EVENT, { plans = nav.catalog() })
      return r
    elseif cmd == 'clear' then return nav.clear()
    elseif cmd == 'invert' then return nav.invert()
    end
    return 'unknown command ' .. tostring(cmd)
  end)
  if not ok then log('E', 'fpl ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  airportsMsg = ok and err or tostring(err)
  airportsIn = 0
end

-- what the SYS page's STATUS shows: each part's version (BeamNG.Earth's while its app is connected)
local function versions()
  local v = { game = rawget(_G, 'beamng_versiond'), luaLoadedAt = LOADED_AT, vehicle = shared.model }
  local ok, f = pcall(readFile, VERSION_FILE)
  v.flight = ok and type(f) == 'string' and f:match('[%w%.%-]+') or 'dev'
  local api = rawget(_G, 'beamngEarth_api')
  if api then
    local mok, major, minor = pcall(api.version)
    if mok and major then v.earthApi = tostring(major) .. '.' .. tostring(minor) end
    if type(api.earthVersion) == 'function' then
      local eok, e = pcall(api.earthVersion)
      v.earth = eok and e or nil
    end
  end
  return v
end

-- the settings Lua itself uses
local function applySettings()
  nav.setRepeat(settings.get().repeatPlan == true)
  fuel.set(settings.get().infiniteFuel == true)
  cabin.set(settings.get().cabinFilter)
  radio.setOff(settings.get().radioOff == true)
end

-- settings from the SYS page (beamngFlight/settings.lua): 'get' (send them), 'set' key value (nil: the default). Both
-- answered with UI_SETTINGS_EVENT: { values = what the user changed, versions }.
function M.settings(cmd, key, value)
  local ok, err = pcall(function()
    local r
    if cmd == 'set' then r = settings.set(key, value); applySettings() end
    guihooks.trigger(UI_SETTINGS_EVENT, { values = settings.get(), versions = versions() })
    return r
  end)
  if not ok then log('E', 'settings ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  if not ok or err then airportsMsg, airportsIn = ok and err or tostring(err), 0 end
end

-- the UI layouts (the settings panel and Getting Started, ui/.../shared/layouts.vue, welcome.vue; beamngFlight/layout.lua):
-- 'list', 'back', or 'fresh' / 'copy' / 'use' with arg. Answered with UI_LAYOUTS_EVENT: layout.list() plus msg (what was done) or error.
function M.layout(cmd, arg)
  local out
  local ok, err = pcall(function()
    local msg = cmd ~= 'list' and layout.act(cmd, arg) or nil
    out = layout.list()
    out.msg = msg
  end)
  if not ok then
    log('E', 'layout ' .. tostring(cmd) .. ': ' .. tostring(err))
    local lok, l = pcall(layout.list)
    out = lok and l or {}
    out.error = tostring(err)
  end
  guihooks.trigger(UI_LAYOUTS_EVENT, out)
end

-- the radar altimeter's zero (SYS page): 'set' takes the current height as the plane's zero (only parked on the
-- ground), 'clear' forgets it. The answer shows in the MFD's message line.
function M.raZero(cmd)
  local ok, err = pcall(function()
    local key = raZeroKey()
    if not key then return 'RA zero: no vehicle' end
    if cmd == 'clear' then
      settings.set(key, nil)
      return 'RA zero cleared for ' .. shared.model
    elseif cmd == 'set' then
      local f = state and state.fields or {}
      if not f.agl then return 'RA zero: no height above ground (BeamNG.Earth only)' end
      if f.agl > RA_ZERO_MAX_M or math.abs(f.gs or 0) > RA_ZERO_MAX_SPEED or math.abs(f.vs or 0) > RA_ZERO_MAX_SPEED then
        return 'RA zero: park on the ground first'
      end
      local r = settings.set(key, math.floor(f.agl * 100 + 0.5) / 100)
      return r or string.format('RA zero for %s: %.2f m', shared.model, f.agl)
    end
    return 'unknown command ' .. tostring(cmd)
  end)
  if not ok then log('E', 'raZero ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  airportsMsg, airportsIn = ok and err or tostring(err), 0
end

-- The planes to start with, for the Getting Started panel (#89): every plane profile with mod.suggest, in its order (planes/,
-- also those from other mods' folders, #73), with whether the plane is installed (its /vehicles/<model> folder).
-- Answered with UI_PLANES_EVENT { planes = { { model, name, id, installed } } } or { error }.
function M.planes()
  local out = {}
  local ok, err = pcall(function()
    for _, path in ipairs(FS:findFiles('/lua/ge/extensions/beamngFlight/planes/', '*.lua', 0, false, false) or {}) do
      local model = path:match('([^/]+)%.lua$')
      local mod = 'beamngFlight/planes/' .. tostring(model)
      package.loaded[mod] = nil   -- (read fresh, as the autopilot does: an edited profile counts at once)
      local pok, p = pcall(require, mod)
      if not pok then log('E', 'planes: ' .. mod .. ': ' .. tostring(p))
      elseif type(p) == 'table' and type(p.mod) == 'table' and p.mod.suggest and p.mod.id then
        out[#out + 1] = { model = model, name = p.name or model, id = p.mod.id, order = tonumber(p.mod.suggest) or 99,
          installed = FS:directoryExists('/vehicles/' .. model .. '/') or false }
      end
    end
    table.sort(out, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.name < b.name end)
  end)
  if not ok then log('E', 'planes: ' .. tostring(err)) end
  guihooks.trigger(UI_PLANES_EVENT, ok and { planes = out } or { error = tostring(err) })
end

-- A plane mod's page in the game's own mod repository (#89): the plane links on the HELP page and Getting Started
-- (planes/<model>.lua's mod.id; tools/guide.py puts them into the guide). The game can't open web pages, but its
-- repository shows a mod by its id, with a one-click subscribe. Since 0.40 the menus go through the game's router
-- (ui_router.navigate; in a level the pause menu's route, whose Back leads to the pause menu's system page):
-- <game>/lua/ge/extensions/ui/router/routes/pause.lua and mods.lua. core_repository.uiShowMod, what the website's
-- "open in game" links run, sends an old Angular event that no longer gets there (tested 2026-12-08): kept only as
-- the fallback for a game without the router. extensions.<name> loads a module on demand (common/extensions.lua's
-- __index). A failure shows in the MFD's message line.
function M.showMod(id)
  local ok, err = pcall(function()
    if type(id) ~= 'string' or not id:match('^[0-9A-Z]+$') then return 'mod page: bad mod id ' .. tostring(id) end
    local router = extensions.ui_router
    if router and router.navigate then
      local r = router.navigate('pause.mods.details', { modId = id })
      if type(r) == 'table' and r.success == false then
        return 'mod page: the game\'s router refused pause.mods.details: ' .. tostring(r.reason or r.error or r.code)
      end
      return
    end
    local repo = extensions.core_repository
    if not (repo and repo.uiShowMod) then return 'mod page: neither ui_router nor core_repository.uiShowMod is there' end
    repo.uiShowMod(id)
  end)
  if not ok then err = 'mod page: ' .. tostring(err) end
  if err then log('E', err); airportsMsg, airportsIn = err, 0 end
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

-- the map's base map: the tiles it wants (a JSON list { {z, x, y, layer}, ... }, beamngFlight/tiles.lua), answered
-- with UI_TILES_EVENT (those that are there)
function M.tiles(listJson)
  local ok, out = pcall(function() return tiles.ask(jsonDecode(listJson)) end)
  if not ok then log('E', 'tiles: ' .. tostring(out)); out = { error = tostring(out) } end
  guihooks.trigger(UI_TILES_EVENT, out)
end

-- the base map's imagery credits for the lat / lon box the map shows, answered with UI_TILES_EVENT { credits }
function M.tileCredits(s, w, n, e)
  s, w, n, e = tonumber(s), tonumber(w), tonumber(n), tonumber(e)
  if not (s and w and n and e) then return end
  local ok, text = pcall(tiles.credits, s, w, n, e)
  if not ok then log('E', 'tiles.credits: ' .. tostring(text)) end
  guihooks.trigger(UI_TILES_EVENT, { credits = ok and text or {} })
end

-- the map's terrain layer: elevations round lat / lon within radius m (beamngFlight/terrain.lua), answered with
-- UI_TERRAIN_EVENT; sampling goes on in onUpdate while the map keeps asking
function M.terrain(lat, lon, radius)
  lat, lon, radius = tonumber(lat), tonumber(lon), tonumber(radius)
  if not (lat and lon and radius) then return end
  local ok, out = pcall(terrain.want, lat, lon, math.min(radius, 1000000))
  if not ok then log('E', 'terrain: ' .. tostring(out)); out = { error = tostring(out) } end
  guihooks.trigger(UI_TERRAIN_EVENT, out)
end

-- the timers from the MFD's UTIL page (beamngFlight/clock.lua): 'startStop', 'reset', 'mode', 'set' seconds,
-- 'resetFlight', 'resetDep'; a refusal shows in the MFD's message line
function M.timer(cmd, arg)
  local ok, err = pcall(clock.command, cmd, arg)
  if not ok then log('E', 'timer ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  if not ok or err then airportsMsg, airportsIn = ok and err or tostring(err), 0 end
end

-- radio commands (beamngFlight/radio.lua): 'get' (send the state), 'standby' / 'active' frequency (kHz or MHz), 'swap', 'volume' 0-1,
-- 'squelch' true / false; n = the COM (default 1). From the MFD's RADIO page (radio.vue), or the dev remote:
-- python3 dev/remote.py lua 'beamngFlight_core.radio("active", 124.65)'. A refusal shows in the MFD's message line.
function M.radio(cmd, a, n)
  local ok, err = pcall(radio.command, cmd, a, n)
  if not ok then log('E', 'radio ' .. tostring(cmd) .. ': ' .. tostring(err)) end
  if not ok or err then airportsMsg, airportsIn = ok and err or tostring(err), 0 end
end

-- the UI's radio audio needs a spoken item (speech.lua) in about inS seconds: sent on 'BeamNGFlightSpeech' when made
function M.speechWant(key, inS)
  local ok, err = pcall(speech.want, key, inS)
  if not ok then log('E', 'speech.want: ' .. tostring(err)) end
end

-- the UI's radio audio reports trouble (or nil: fine); shown on the PFD's status line through radio.status()
function M.radioAudio(err)
  local ok, e = pcall(radio.audioError, err)
  if not ok then log('E', 'radio.audioError: ' .. tostring(e)) end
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
  nav.init(function(level, msg) log(level, msg) end)
  settings.init(function(level, msg) log(level, msg) end)
  local sok, serr = pcall(applySettings)
  if not sok then log('E', 'settings: ' .. tostring(serr)) end
  direct.init(function(level, msg) log(level, msg) end, airports, nav)
  clock.init(function(level, msg) log(level, msg) end)
  local lok, lerr = pcall(lights.init, function(level, msg) log(level, msg) end, airports)
  if not lok then log('E', 'lights.init: ' .. tostring(lerr)) end
  pcall(layout.init, function(level, msg) log(level, msg) end, settings)
  local sok, serr = pcall(speech.init, function(level, msg) log(level, msg) end, function(key, rate, n, data)
    guihooks.trigger(UI_SPEECH_EVENT, { key = key, rate = rate, n = n, data = data })
  end)
  if not sok then log('E', 'speech.init: ' .. tostring(serr)) end
  frametime.init(function(level, msg) log(level, msg) end)
  scheduler.init(function(level, msg) log(level, msg) end)
  pcall(atis.init, function(level, msg) log(level, msg) end, airports, metar, speech)
  local rok, rerr = pcall(radio.init, function(level, msg) log(level, msg) end, airports, settings, speech, atis)
  if not rok then log('E', 'radio.init: ' .. tostring(rerr)) end
  local cok, cerr = pcall(function()
    companion.init(function(level, msg) log(level, msg) end, function() return versions().flight end)
    metar.init(function(level, msg) log(level, msg) end, companion)
    net.init(function(level, msg) log(level, msg) end, companion, settings, radio)
  end)
  if not cok then log('E', 'companion.init: ' .. tostring(cerr)) end
end

-- BeamNG.Earth moved the world's origin (its API's event): the airport lights follow
function M.onBeamNGEarthRebased()
  local ok, err = pcall(lights.rebased)
  if not ok then log('E', 'lights.rebased: ' .. tostring(err)) end
end

-- A level ended / started: the lights' scene objects die with the level, so they start again from nothing
function M.onClientEndMission()
  local ok, err = pcall(lights.levelEnded)
  if not ok then log('E', 'lights.levelEnded: ' .. tostring(err)) end
end

function M.onClientStartMission()
  local ok, err = pcall(lights.levelStarted)
  if not ok then log('E', 'lights.levelStarted: ' .. tostring(err)) end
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
  pcall(lights.stop)
  pcall(companion.stop)   -- (its socket closed, or a reload would leave the old one open)
end

function M.onUpdate(dtReal, dtSim)
  -- each part runs through frametime.part: its own pcall (a broken part never stops the others), its error logged
  -- once per message and kept for the status line, and its time per frame for the dev page (frametime.lua, #106)
  local part = frametime.part
  frametime.beginFrame()
  part('state', function()
    trackVehicle(dtReal)
    state = buildState(dtReal)
  end)
  part('terrain', terrain.update, dtReal)
  part('lights', lights.update, dtReal, dtSim)
  part('layout', layout.update, dtReal)   -- (it reports its own failures; this catches the rest)
  part('fuel', fuel.update, dtReal)
  part('cabin', cabin.update)
  lightIn = lightIn - dtReal
  if lightIn <= 0 then
    lightIn = LIGHT_EVERY_S
    local lok, l = part('light state', readLight)
    light = lok and l or (not lok and 'error') or nil
  end
  if state then
    state.light = light ~= 'error' and light or nil
    part('clock', function()
      clock.update(dtReal, dtSim, state.fields, shared.paused)
      state.clock = clock.ui()
    end)
    state.airports = airports.status()
    -- the lights on the PFD's status line only when broken (inactive by day or far from airports is normal)
    local ls = lights.status()
    if frametime.err('lights') or ls.state == 'error' then
      state.sources[#state.sources + 1] = { id = 'lights', name = 'Lights', state = 'error',
        reason = frametime.err('lights') or ls.reason }
    end
    state.lights = ls
    -- the layout's set-up on the PFD's status line only when it failed
    local ys = layout.status()
    if frametime.err('layout') or ys.state == 'error' then
      state.sources[#state.sources + 1] = { id = 'layout', name = 'UI layout', state = 'error',
        reason = frametime.err('layout') or ys.reason }
    end
    -- the radios (a part of their own): reception, and their state to the UI when it changed. Sent whether or not the
    -- panel said hello: the radio's sound lives in the UI and should follow a tuning at once.
    part('radio', function()
      radio.update(dtReal, dtSim, state.fields, shared.paused)
      local msg = radio.message(dtReal)
      if msg then guihooks.trigger(UI_RADIO_EVENT, msg) end
    end)
    local rs = radio.status()
    local radioErr = frametime.err('radio') or frametime.err('speech')
    if radioErr or rs.state == 'error' then
      state.sources[#state.sources + 1] = { id = 'radio', name = 'Radio', state = 'error', reason = radioErr or rs.reason }
    end
    local ss = speech.status()
    if ss.state == 'error' then
      state.sources[#state.sources + 1] = { id = 'speech', name = 'Speech', state = 'error', reason = ss.reason }
    end
    -- the companion add-on and its METARs (a part of their own): only a fetch or protocol error is shown on the
    -- status line; "not running" is normal
    part('companion', function()
      companion.update(dtReal, state.fields)
      state.companion = companion.ui()
      state.metar = metar.ui()
    end)
    local ms = metar.status()
    if frametime.err('companion') or ms.state == 'error' then
      state.sources[#state.sources + 1] = { id = 'companion', name = 'Companion', state = 'error',
        reason = frametime.err('companion') or ms.reason }
    end
    -- the flight network (a part of its own, through the companion): our state out, the other players in; the radio
    -- hears them. Shown on the status line only when refused or broken (no server set is normal)
    part('net', function()
      net.update(dtReal, state.fields)
      radio.setPlayers(net.peers())
      local frames = net.takeVoice()
      if frames then guihooks.trigger(UI_VOICE_EVENT, { frames = frames }) end
      state.net = net.ui()
    end)
    local ns = net.status()
    if frametime.err('net') or ns.state == 'error' then
      state.sources[#state.sources + 1] = { id = 'net', name = 'Network', state = 'error',
        reason = frametime.err('net') or ns.reason }
    end
    -- the navigator before the autopilot: NAV reads this frame's active leg
    local dok, dto = part('nav', function()
      direct.update(dtReal, state)
      nav.update(dtReal, state)
      state.nav = nav.ui()
      return nav.target()
    end)
    state.dto = dok and dto or nil
    part('autopilot', function()
      autopilot.update(dtReal, shared, state)
      state.ap = autopilot.ui()
    end)
  end

  -- to the UI (timed too: the state is encoded to JSON for the UI each time it's sent)
  part('ui', function()
    -- the flight plan when it changed (and now and then, for a UI that just opened)
    planIn = planIn - dtReal
    if panelFor > 0 and (nav.version() ~= planSent or planIn <= 0) then
      planIn, planSent = UI_PLAN_S, nav.version()
      local fok, fp = pcall(nav.plan)
      if fok then guihooks.trigger(UI_PLAN_EVENT, fp) else log('E', 'nav.plan: ' .. tostring(fp)) end
    end
    panelFor = panelFor - dtReal
    sendIn = sendIn - dtReal
    if panelFor > 0 and sendIn <= 0 and state then
      sendIn = UI_SEND_S
      guihooks.trigger(UI_EVENT, state)
    end
    airportsIn = airportsIn - dtReal
    if panelFor > 0 and airportsIn <= 0 then airportsIn = UI_AIRPORTS_S; sendAirports() end
  end)
  -- last, the background jobs (speech, the nearest airports): what's left of the frame, within one budget. Not a
  -- part itself: each job step is one (frametime), and parts inside parts would be counted twice.
  local sok, serr = pcall(scheduler.update, dtReal)
  if not sok then log('E', 'scheduler: ' .. tostring(serr)) end
  frametime.endFrame(dtReal)
end

return M
