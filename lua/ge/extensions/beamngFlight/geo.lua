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

-- the point d m from lat / lon along initial course brg
function M.destination(lat, lon, brg, d)
  local p1, l1, t, a = rad(lat), rad(lon), rad(brg), d / M.R
  local p2 = asin(sin(p1) * cos(a) + cos(p1) * sin(a) * cos(t))
  local l2 = l1 + atan2(sin(t) * sin(a) * cos(p1), cos(a) - sin(p1) * sin(p2))
  return deg(p2), (deg(l2) + 540) % 360 - 180
end

-- the point (lat3, lon3) against the great circle from point 1 to point 2: cross-track distance (m, positive = right
-- of the course) and along-track distance from point 1 (m, negative = behind it)
function M.crossAlong(lat1, lon1, lat2, lon2, lat3, lon3)
  local d13 = M.distance(lat1, lon1, lat3, lon3) / M.R
  local t13, t12 = rad(M.bearing(lat1, lon1, lat3, lon3)), rad(M.bearing(lat1, lon1, lat2, lon2))
  local xt = asin(math.max(-1, math.min(1, sin(d13) * sin(t13 - t12))))
  local c = cos(xt)
  local at = c > 1e-9 and math.acos(math.max(-1, math.min(1, cos(d13) / c))) or 0
  if cos(t13 - t12) < 0 then at = -at end
  return xt * M.R, at * M.R
end

return M
