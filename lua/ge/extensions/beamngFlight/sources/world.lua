-- Source 'world': the player's vehicle in raw world terms (GE vehicle object): z as altitude, +y as north. The
-- fallback off BeamNG.Earth, and while BeamNG.Earth can't give a pose (map open, rebasing).

local M = { id = 'world', name = 'World' }

function M.read(ctx)
  local veh = ctx.veh
  if not veh then return nil, 'no vehicle' end
  local p, d, v = veh:getPosition(), veh:getDirectionVector(), veh:getVelocity()
  return {
    alt = p.z,
    heading = (math.deg(math.atan2(d.x, d.y)) + 360) % 360,
    gs = math.sqrt(v.x * v.x + v.y * v.y),
    vs = v.z,
  }
end

return M
