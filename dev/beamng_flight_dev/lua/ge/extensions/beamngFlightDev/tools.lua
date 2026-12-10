-- beamngFlightDev_tools (development only, never released): switches for testing, shown in Mod Dev Tools.
-- Infinite fuel: a shortcut to BeamNG.Flight's own DEBUG setting `infiniteFuel` (its MFD SYS page; the hold is in
-- beamng_flight's lua/ge/extensions/beamngFlight/fuel.lua), so the two switches are one.
-- Cabin filter: a shortcut to BeamNG.Flight's own DEBUG setting `cabinFilter` (the override is in beamng_flight's
-- lua/ge/extensions/beamngFlight/cabin.lua).
-- Autopilot trace: the autopilot's detailed log line twice a second (beamngFlight_ap.setTrace), for tuning; off, it
-- logs one summary line every 30 s. Pushed to the player vehicle every second while on, so a vehicle Lua reload or
-- a vehicle switch picks it up again.
-- Fuel load: every fuel tank of the player vehicle set to the same share of its capacity (empty, half, full), through
-- the game's own call (lua/vehicle/energyStorage/fuelTank.lua: setRemainingRatio); the game puts the fuel's mass on the
-- tank's nodes, so the weight follows. If infinite fuel is on, its held level (beamngFlight/fuel.lua's
-- beamngFlightFuel, in the vehicle) is moved too, or it would put the old level back. What's on board (litres, kg,
-- capacity) is asked from the vehicle every FUEL_POLL_S for the panel.
-- BeamNG.Earth CPUs: a CPU cap on BeamNG.Earth's server, set by dev/cpucap.py (the game's Lua can't write cgroups),
-- asked over UDP on 127.0.0.1; its answers are polled every frame, without blocking. Started with dev/earth.sh.

local M = {}

local apTrace = false
local traceWait = 0
local TRACE_CMD = 'if beamngFlight_ap and beamngFlight_ap.setTrace then beamngFlight_ap.setTrace(%s) end'

local CAP_PORT = 51919
local CAP_POLL_S = 0.5   -- (AUTO changes it by itself: show it live)
local capSock = nil
local capWait = 0
local capStatus = nil   -- the helper's last answer; nil: no answer (not running)
local capAsked = nil    -- when the last request went out without an answer yet

local function out(level, msg) log(level, 'beamngFlightDev', msg) end

local FUEL_POLL_S = 1
local fuelWait = 0
local fuelLoad = nil   -- { l, kg, capL } from the vehicle; nil: no answer yet / no fuel tanks
local FUEL_SET = [[
for n, s in pairs(energyStorage.getStorages()) do
  if s.type == 'fuelTank' and (s.capacity or 0) > 0 and s.setRemainingRatio then
    s:setRemainingRatio(%s)
    if beamngFlightFuel and beamngFlightFuel[n] then beamngFlightFuel[n] = %s end
  end
end]]
local FUEL_QUERY = [[
local l, kg, cap = 0, 0, 0
for _, s in pairs(energyStorage.getStorages()) do
  if s.type == 'fuelTank' and (s.capacity or 0) > 0 then
    local rem = s.remainingVolume or 0
    l, cap, kg = l + rem, cap + s.capacity, kg + rem * (s.fuelLiquidDensity or 0)
  end
end
obj:queueGameEngineLua(string.format('if beamngFlightDev_tools then beamngFlightDev_tools.fuelLoadIn(%.1f, %.1f, %.1f) end', l, kg, cap))]]

-- ratio 0..1 of each fuel tank's capacity
function M.setFuelLoad(ratio)
  ratio = math.max(0, math.min(1, tonumber(ratio) or 0))
  local v = getPlayerVehicle(0)
  if not v then return out('W', 'tools: fuel load: no player vehicle') end
  v:queueLuaCommand(string.format(FUEL_SET, ratio, ratio))
  fuelWait = 0.2
  out('I', string.format('tools: fuel load %.0f %%', ratio * 100))
end
function M.fuelLoadIn(l, kg, cap) fuelLoad = cap > 0 and { l = l, kg = kg, capL = cap } or nil end
function M.fuelLoad() return fuelLoad end

-- (through beamngFlight_core.settings, so the MFD's SYS page shows the change; nil while BeamNG.Flight isn't loaded)
function M.setInfiniteFuel(on)
  local core = rawget(_G, 'beamngFlight_core')
  if not (core and core.settings) then return out('W', 'tools: infinite fuel: beamngFlight_core not loaded') end
  core.settings('set', 'infiniteFuel', on == true or nil)
  out('I', 'tools: infinite fuel ' .. (on == true and 'on' or 'off'))
end
function M.infiniteFuel()
  local st = package.loaded['beamngFlight/settings']
  if not (rawget(_G, 'beamngFlight_core') and st and st.get) then return nil end
  return st.get().infiniteFuel == true
end

function M.setApTrace(on)
  apTrace = on == true
  traceWait = 0
  local v = getPlayerVehicle(0)
  if v and not apTrace then v:queueLuaCommand(string.format(TRACE_CMD, 'false')) end
  out('I', 'tools: autopilot trace ' .. (apTrace and 'on' or 'off'))
end
function M.apTrace() return apTrace end

-- (through beamngFlight_core.settings, so the MFD's SYS page shows the change; nil: the vehicle's own)
function M.setCabinFilter(v)
  local core = rawget(_G, 'beamngFlight_core')
  if not (core and core.settings) then return out('W', 'tools: cabin filter: beamngFlight_core not loaded') end
  v = tonumber(v)
  v = v and math.floor(math.max(0, math.min(1, v)) * 10 + 0.5) / 10 or nil   -- (the SYS page's steps)
  core.settings('set', 'cabinFilter', v)
  out('I', 'tools: cabin filter ' .. (v and string.format('%.1f', v) or "the vehicle's own"))
end
-- { value = what's applied now, override = true while BeamNG.Flight's setting overrides it }
function M.cabinFilter()
  local cs = rawget(_G, 'core_sounds')
  local st = package.loaded['beamngFlight/settings']
  return { value = cs and cs.cabinFilterStrength, override = st and st.get and type(st.get().cabinFilter) == 'number' or false }
end

local function capSend(req)
  if not capSock then
    local ok, socket = pcall(require, 'socket')
    if not ok then return end
    capSock = socket.udp()
    capSock:settimeout(0)
    capSock:setpeername('127.0.0.1', CAP_PORT)
  end
  capSock:send(jsonEncode(req))
  capAsked = capAsked or os.clock()
end
-- cpus: a number, 'auto' (dev/cpucap.py sets it from the machine's CPU usage), or nil for no cap
function M.setCpuCap(cpus)
  capSend({ cmd = 'set', cpus = cpus == 'auto' and 'auto' or tonumber(cpus) })
end
-- { helper = false } while dev/cpucap.py doesn't answer; else its answer: { ok, cpus, applied, earth, error, ... }
function M.cpuCap()
  if not capStatus then return { helper = false } end
  local r = { helper = true }
  for k, v in pairs(capStatus) do r[k] = v end
  return r
end

function M.onExtensionUnloaded()
  if capSock then capSock:close(); capSock = nil end
end

function M.onUpdate(dtReal)
  fuelWait = fuelWait - dtReal
  if fuelWait <= 0 then
    fuelWait = FUEL_POLL_S
    local v = getPlayerVehicle(0)
    if v then v:queueLuaCommand(FUEL_QUERY) else fuelLoad = nil end
  end
  capWait = capWait - dtReal
  if capWait <= 0 then capWait = CAP_POLL_S; capSend({ cmd = 'get' }) end
  if capSock then
    for _ = 1, 4 do
      local msg = capSock:receive()
      if not msg then break end
      local ok, t = pcall(jsonDecode, msg)
      if ok and type(t) == 'table' then capStatus, capAsked = t, nil end
    end
    if capAsked and os.clock() - capAsked > 3 * CAP_POLL_S then capStatus, capAsked = nil, nil end
  end
  if apTrace then
    traceWait = traceWait - dtReal
    if traceWait <= 0 then
      traceWait = 1
      local v = getPlayerVehicle(0)
      if v then v:queueLuaCommand(string.format(TRACE_CMD, 'true')) end
    end
  end
end

return M
