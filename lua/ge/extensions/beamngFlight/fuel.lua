-- Infinite fuel (the MFD's SYS page, DEBUG: for testing, real units have nothing like it). While on, about once a
-- second each fuel tank and battery of the player vehicle is put back to the level it had when the switch went on (or
-- when the vehicle was first seen), through the game's own storage call (lua/vehicle/energyStorage/fuelTank.lua,
-- electricBattery.lua: setRemainingRatio). Held, not filled: a plane's empty tanks stay empty and its weight stays as
-- it was (the Strato has empty wing tanks). Stored with the other settings (settings.json `infiniteFuel`).
-- (Moved here from the dev-only Mod Dev Tools, whose switch now sets this setting.)

local M = {}

local TOP_UP_S = 1
-- (in the vehicle's VM; the levels in a global of its own, gone with the VM: a new vehicle starts from its own levels)
local HOLD = [[
beamngFlightFuel = beamngFlightFuel or {}
for n, s in pairs(energyStorage.getStorages()) do
  if (s.type == 'fuelTank' or s.type == 'electricBattery') and s.setRemainingRatio then
    if not beamngFlightFuel[n] then beamngFlightFuel[n] = s.remainingRatio end
    s:setRemainingRatio(beamngFlightFuel[n])
  end
end]]
local RELEASE = 'beamngFlightFuel = nil'

local on = false
local wait = 0

-- on / off (from the setting, core.lua applySettings); the levels are taken afresh at each switch-on
function M.set(want)
  want = want == true
  if want == on then return end
  on, wait = want, 0
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(RELEASE) end
end

function M.update(dt)
  if not on then return end
  wait = wait - dt
  if wait > 0 then return end
  wait = TOP_UP_S
  local v = getPlayerVehicle(0)
  if v then v:queueLuaCommand(HOLD) end
end

return M
