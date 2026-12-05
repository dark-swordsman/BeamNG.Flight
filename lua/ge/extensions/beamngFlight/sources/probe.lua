-- Source 'probe': the vehicle-side measurements of beamngFlight_probe (lua/vehicle/extensions/beamngFlight/probe.lua).
-- Loads that extension into the player's plane, unloads it from a plane the player left, and loads it again when its
-- data stops (a vehicle Lua reload, Ctrl+R, drops vehicle extensions).

local M = { id = 'probe', name = 'Plane probe' }

local VEH_EXT = 'beamngFlight_probe'
local STALE_S = 0.5     -- data older than this doesn't count
local RELOAD_S = 2      -- with no data, ask the vehicle to load the extension again this often

local clock = 0
local packet, packetVeh, packetAt = nil, nil, -1
local loadedInto = nil  -- vehicle id we loaded it into
local retryIn = 0

local function load(veh)
  veh:queueLuaCommand(string.format('if not %s then extensions.load(%q) end', VEH_EXT, VEH_EXT))
end

local function unload(id)
  local veh = be:getObjectByID(id)
  if veh then veh:queueLuaCommand(string.format('if %s then extensions.unload(%q) end', VEH_EXT, VEH_EXT)) end
end

function M.onVehicle(ctx)
  local want = ctx.plane and ctx.veh and ctx.vehId or nil
  if loadedInto and loadedInto ~= want then unload(loadedInto); loadedInto = nil end
  if want and loadedInto ~= want then
    load(ctx.veh)
    loadedInto, retryIn = want, RELOAD_S
  end
end

-- from the vehicle VM: beamngFlight_core.sourceData('probe', vehId, fields)
function M.receive(vehId, fields)
  if type(fields) ~= 'table' then return end
  packet, packetVeh, packetAt = fields, vehId, clock
end

function M.read(ctx, dt)
  clock = clock + dt
  if ctx.plane == nil then return nil, 'checking the vehicle' end
  if not ctx.plane then return nil, 'not a plane' end
  if packet and packetVeh == ctx.vehId then
    if ctx.paused then packetAt = clock end   -- (a paused vehicle sends nothing: hold its last reading)
    if clock - packetAt <= STALE_S then return packet end
  end
  retryIn = retryIn - dt
  if retryIn <= 0 and ctx.veh then
    retryIn = RELOAD_S
    load(ctx.veh)
    loadedInto = ctx.vehId
  end
  return nil, 'no data from the vehicle (loading ' .. VEH_EXT .. ')'
end

function M.stop()
  if loadedInto then unload(loadedInto); loadedInto = nil end
end

return M
