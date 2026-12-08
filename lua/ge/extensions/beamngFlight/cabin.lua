-- Cabin sound filter (the MFD's SYS page, DEBUG): how muffled the sound is from inside the plane, 0 (not at all) to 1
-- (full), or the plane's own. The vehicle's jbeam `sounds.cabinFilterCoef` (0..1) goes to core_sounds.cabinFilterStrength
-- (lua/vehicle/sounds.lua updateCabinFilter, on spawn and vehicle switch), which core_sounds applies every frame as the
-- FMOD parameter c_CabinFilterReverbStrength. An override is put back there every frame (so a vehicle switch doesn't
-- undo it); back to the plane's own, the vehicle is asked for its value again (sounds.updateCabinFilter()). Stored with
-- the other settings (settings.json `cabinFilter`: a number, none for the plane's own).
-- (Moved here from the dev-only Mod Dev Tools, whose buttons now set this setting.)

local M = {}

local override = nil   -- 0..1, nil: the vehicle's own

function M.set(v)
  v = tonumber(v)
  v = v and math.max(0, math.min(1, v)) or nil
  if v == override then return end
  local was = override
  override = v
  if not v and was then
    local veh = getPlayerVehicle(0)
    if veh then veh:queueLuaCommand('sounds.updateCabinFilter()') end
  end
end

function M.update()
  if not override then return end
  local cs = rawget(_G, 'core_sounds')
  if cs then cs.cabinFilterStrength = override end
end

return M
