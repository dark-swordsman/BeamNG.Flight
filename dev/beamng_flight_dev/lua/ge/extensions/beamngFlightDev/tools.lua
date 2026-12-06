-- beamngFlightDev_tools (development only, never released): switches for testing, shown in Mod Dev Tools.
-- Infinite fuel: about once a second, each fuel tank and battery of the player vehicle is put back to the level it had
-- when the switch went on (or when the vehicle was first seen), through the game's own storage call
-- (lua/vehicle/energyStorage/fuelTank.lua, electricBattery.lua: setRemainingRatio). Held, not filled: a plane's empty
-- tanks stay empty and its weight stays as it was (the Strato has empty wing tanks). Not kept across a game restart.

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

function M.onUpdate(dtReal)
  if not infiniteFuel then return end
  wait = wait - dtReal
  if wait > 0 then return end
  wait = TOP_UP_S
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(HOLD) end
end

return M
