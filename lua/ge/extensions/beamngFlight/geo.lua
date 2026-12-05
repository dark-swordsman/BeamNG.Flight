-- Great-circle maths on a sphere (mean Earth radius): good to ~0.5 % against WGS84, plenty for navigation display.
-- Angles in degrees, distances in metres.

local M = {}

M.R = 6371008.8
local rad, deg = math.rad, math.deg
local sin, cos, atan2, sqrt, asin = math.sin, math.cos, math.atan2, math.sqrt, math.asin

-- distance between two points (haversine)
function M.distance(lat1, lon1, lat2, lon2)
  local p1, p2 = rad(lat1), rad(lat2)
  local dp, dl = p2 - p1, rad(lon2 - lon1)
  local a = sin(dp / 2) ^ 2 + cos(p1) * cos(p2) * sin(dl / 2) ^ 2
  return 2 * M.R * asin(math.min(1, sqrt(a)))
end

-- initial true course from point 1 to point 2, 0..360
function M.bearing(lat1, lon1, lat2, lon2)
  local p1, p2 = rad(lat1), rad(lat2)
  local dl = rad(lon2 - lon1)
  local b = deg(atan2(sin(dl) * cos(p2), cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)))
  return (b + 360) % 360
end

return M
