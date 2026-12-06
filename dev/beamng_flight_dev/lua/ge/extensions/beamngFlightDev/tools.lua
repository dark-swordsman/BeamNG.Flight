-- beamngFlightDev_tools (development only, never released): switches for testing, shown in Mod Dev Tools.
-- Infinite fuel: about once a second, each fuel tank and battery of the player vehicle is put back to the level it had
-- when the switch went on (or when the vehicle was first seen), through the game's own storage call
-- (lua/vehicle/energyStorage/fuelTank.lua, electricBattery.lua: setRemainingRatio). Held, not filled: a plane's empty
-- tanks stay empty and its weight stays as it was (the Strato has empty wing tanks). Not kept across a game restart.
-- Cabin filter: how muffled the sound is from inside the plane. The vehicle's jbeam `sounds.cabinFilterCoef` (0..1)
-- goes to core_sounds.cabinFilterStrength (lua/vehicle/sounds.lua updateCabinFilter, on spawn and vehicle switch),
-- which core_sounds applies every frame as the FMOD parameter c_CabinFilterReverbStrength. An override is put back
-- there every frame; off, the vehicle's own value is asked for again (sounds.updateCabinFilter()).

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

local function out(level, msg) log(level, 'beamngFlightDev', msg) end

function M.setInfiniteFuel(on)
  infiniteFuel = on == true
  wait = 0
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(RELEASE) end   -- (on: the levels from now; off: forgotten)
  out('I', 'tools: infinite fuel ' .. (infiniteFuel and 'on' or 'off'))
end
function M.infiniteFuel() return infiniteFuel end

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

function M.onUpdate(dtReal)
  if cabinFilter then
    local cs = rawget(_G, 'core_sounds')
    if cs then cs.cabinFilterStrength = cabinFilter end
  end
  if not infiniteFuel then return end
  wait = wait - dtReal
  if wait > 0 then return end
  wait = TOP_UP_S
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(HOLD) end
end

return M
