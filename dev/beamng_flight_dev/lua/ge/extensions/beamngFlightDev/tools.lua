-- beamngFlightDev_tools (development only, never released): switches for testing, shown in Mod Dev Tools.
-- Infinite fuel: about once a second, each fuel tank and battery of the player vehicle is put back to the level it had
-- when the switch went on (or when the vehicle was first seen), through the game's own storage call
-- (lua/vehicle/energyStorage/fuelTank.lua, electricBattery.lua: setRemainingRatio). Held, not filled: a plane's empty
-- tanks stay empty and its weight stays as it was (the Strato has empty wing tanks). Not kept across a game restart.
-- Cabin filter: how muffled the sound is from inside the plane. The vehicle's jbeam `sounds.cabinFilterCoef` (0..1)
-- goes to core_sounds.cabinFilterStrength (lua/vehicle/sounds.lua updateCabinFilter, on spawn and vehicle switch),
-- which core_sounds applies every frame as the FMOD parameter c_CabinFilterReverbStrength. An override is put back
-- there every frame; off, the vehicle's own value is asked for again (sounds.updateCabinFilter()).
-- Autopilot trace: the autopilot's detailed log line twice a second (beamngFlight_ap.setTrace), for tuning; off, it
-- logs one summary line every 30 s. Pushed to the player vehicle every second while on, so a vehicle Lua reload or
-- a vehicle switch picks it up again.
-- BeamNG.Earth CPUs: a CPU cap on BeamNG.Earth's server, set by dev/cpucap.py (the game's Lua can't write cgroups),
-- asked over UDP on 127.0.0.1; its answers are polled every frame, without blocking. Started with dev/earth.sh.

local M = {}

local TOP_UP_S = 1
-- (in the vehicle's VM; the levels in a global of its own, gone with the VM)
local HOLD = [[
beamngFlightDevFuel = beamngFlightDevFuel or {}
for n, s in pairs(energyStorage.getStorages()) do
  if (s.type == 'fuelTank' or s.type == 'electricBattery') and s.setRemainingRatio then
    if not beamngFlightDevFuel[n] then beamngFlightDevFuel[n] = s.remainingRatio end
    s:setRemainingRatio(beamngFlightDevFuel[n])
  end
end]]
local RELEASE = 'beamngFlightDevFuel = nil'

local infiniteFuel = false
local cabinFilter = nil   -- the override (0..1), nil: the vehicle's own
local wait = 0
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

function M.setInfiniteFuel(on)
  infiniteFuel = on == true
  wait = 0
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(RELEASE) end   -- (on: the levels from now; off: forgotten)
  out('I', 'tools: infinite fuel ' .. (infiniteFuel and 'on' or 'off'))
end
function M.infiniteFuel() return infiniteFuel end

function M.setApTrace(on)
  apTrace = on == true
  traceWait = 0
  local v = getPlayerVehicle(0)
  if v and not apTrace then v:queueLuaCommand(string.format(TRACE_CMD, 'false')) end
  out('I', 'tools: autopilot trace ' .. (apTrace and 'on' or 'off'))
end
function M.apTrace() return apTrace end

function M.setCabinFilter(v)
  v = tonumber(v)
  cabinFilter = v and math.max(0, math.min(1, v)) or nil
  out('I', 'tools: cabin filter ' .. (cabinFilter and string.format('%.2f', cabinFilter) or "the vehicle's own"))
  if not cabinFilter then
    local veh = getPlayerVehicle(0)
    if veh then veh:queueLuaCommand('sounds.updateCabinFilter()') end
  end
end
-- { value = what's applied now, override = true while ours }
function M.cabinFilter()
  local cs = rawget(_G, 'core_sounds')
  return { value = cs and cs.cabinFilterStrength, override = cabinFilter ~= nil }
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
  if cabinFilter then
    local cs = rawget(_G, 'core_sounds')
    if cs then cs.cabinFilterStrength = cabinFilter end
  end
  if apTrace then
    traceWait = traceWait - dtReal
    if traceWait <= 0 then
      traceWait = 1
      local v = getPlayerVehicle(0)
      if v then v:queueLuaCommand(string.format(TRACE_CMD, 'true')) end
    end
  end
  if not infiniteFuel then return end
  wait = wait - dtReal
  if wait > 0 then return end
  wait = TOP_UP_S
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(HOLD) end
end

return M
