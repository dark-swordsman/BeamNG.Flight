-- beamngFlight_core: the mod's GE entry point. For now it only proves the mod loads and says what it can see:
-- BeamNG.Earth's modding API (beamngEarth_api) and whether the player's vehicle is a plane (has the stock
-- airplaneSurfaces controller). Features hang off this once the first milestone is agreed (docs/ROADMAP.md).

local M = {}

local TAG = 'beamngFlight'
local CHECK_S = 5          -- how often to look at the player's vehicle and BeamNG.Earth again

local checkIn = 0
local last = {}            -- what was last logged, so the log only shows changes

local function log(level, msg) _G.log(level, TAG, msg) end

local function changed(key, value)
  if last[key] == value then return false end
  last[key] = value
  return true
end

local function earthStatus()
  local api = rawget(_G, 'beamngEarth_api')
  if not api then return 'not loaded' end
  local ok, major, minor = pcall(api.version)
  if not ok then return 'error: ' .. tostring(major) end
  local readyOk, ready = pcall(api.ready)
  return string.format('API %s.%s, %s', tostring(major), tostring(minor),
    readyOk and (ready and 'ready' or 'not ready') or ('ready() failed: ' .. tostring(ready)))
end

local function check()
  local s = earthStatus()
  if changed('earth', s) then log('I', 'BeamNG.Earth: ' .. s) end

  local veh = getPlayerVehicle and getPlayerVehicle(0)
  local id = veh and veh:getID() or -1
  if changed('veh', id) and veh then
    -- a plane is anything with the stock airplaneSurfaces controller; the vehicle VM answers through vehicleReport
    veh:queueLuaCommand(string.format([[
      local isPlane = controller.getController('airplaneSurfaces') ~= nil
      obj:queueGameEngineLua('if beamngFlight_core then beamngFlight_core.vehicleReport(%d, ' .. tostring(isPlane) .. ') end')
    ]], id))
  end
end

-- called back from the vehicle VM
function M.vehicleReport(id, isPlane)
  local veh = be:getObjectByID(id)
  local model = veh and veh:getJBeamFilename() or '?'
  log('I', string.format('player vehicle %d (%s): %s', id, model, isPlane and 'plane' or 'not a plane'))
end

function M.onExtensionLoaded()
  log('I', 'loaded')
  last = {}
end

function M.onUpdate(dtReal)
  checkIn = checkIn - dtReal
  if checkIn > 0 then return end
  checkIn = CHECK_S
  local ok, err = pcall(check)
  if not ok and changed('err', tostring(err)) then log('E', 'check failed: ' .. tostring(err)) end
end

return M
