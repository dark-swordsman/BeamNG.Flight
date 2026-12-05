-- Source 'world': the player's vehicle in raw world terms (GE vehicle object): z as altitude, +y as north. The
-- fallback off BeamNG.Earth, and while BeamNG.Earth can't give a pose (map open, rebasing).

local M = { id = 'world', name = 'World' }
local TRACK_MIN_GS = 2.5   -- m/s, as sources/earth.lua

function M.read(ctx)
  local veh = ctx.veh
  if not veh then return nil, 'no vehicle' end
  local p, d, v = veh:getPosition(), veh:getDirectionVector(), veh:getVelocity()
  local gs = math.sqrt(v.x * v.x + v.y * v.y)
  return {
    track = gs >= TRACK_MIN_GS and (math.deg(math.atan2(v.x, v.y)) + 360) % 360 or nil,
    alt = p.z,
    heading = (math.deg(math.atan2(d.x, d.y)) + 360) % 360,
    gs = gs,
    vs = v.z,
  }
end

return M
