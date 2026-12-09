-- Magnetic variation (declination): the angle between true north and where a compass points, at a place and date,
-- from the World Magnetic Model 2025 (WMM2025, NOAA / NGA, public domain; docs/references/navigation.md). Real
-- broadcasts speak wind in magnetic degrees while METARs give it in true (docs/references/radios.md), and runway
-- numbers, headings and charts are magnetic, so anything that talks to the pilot in compass terms goes through this.
--
-- How it works, in plain words: the Earth's main field is a sum of spherical harmonics up to degree 12 whose
-- coefficients (and their yearly change) NOAA publishes every five years. For a place, the field's north and east
-- parts are summed from them, and the declination is the angle of that horizontal field from true north: east
-- positive (magnetic = true - declination). The place is turned from the map's (geodetic, WGS84) latitude into the
-- geocentric one the model uses. Accuracy: about half a degree at most places, worse near the magnetic poles.
--
-- LATER: WMM2025 is valid from 2025.0 to 2030.0; past that it extrapolates (slowly getting worse): swap in WMM2030's
-- coefficients when it's out (end of 2029).

local M = {}

local EPOCH = 2025.0
local MAXN = 12
-- WMM2025's coefficients, from its WMM.COF (n, m, g, h in nT, and their change in nT a year)
local COF = [[
1 0 -29351.8 0.0 12.0 0.0
1 1 -1410.8 4545.4 9.7 -21.5
2 0 -2556.6 0.0 -11.6 0.0
2 1 2951.1 -3133.6 -5.2 -27.7
2 2 1649.3 -815.1 -8.0 -12.1
3 0 1361.0 0.0 -1.3 0.0
3 1 -2404.1 -56.6 -4.2 4.0
3 2 1243.8 237.5 0.4 -0.3
3 3 453.6 -549.5 -15.6 -4.1
4 0 895.0 0.0 -1.6 0.0
4 1 799.5 278.6 -2.4 -1.1
4 2 55.7 -133.9 -6.0 4.1
4 3 -281.1 212.0 5.6 1.6
4 4 12.1 -375.6 -7.0 -4.4
5 0 -233.2 0.0 0.6 0.0
5 1 368.9 45.4 1.4 -0.5
5 2 187.2 220.2 0.0 2.2
5 3 -138.7 -122.9 0.6 0.4
5 4 -142.0 43.0 2.2 1.7
5 5 20.9 106.1 0.9 1.9
6 0 64.4 0.0 -0.2 0.0
6 1 63.8 -18.4 -0.4 0.3
6 2 76.9 16.8 0.9 -1.6
6 3 -115.7 48.8 1.2 -0.4
6 4 -40.9 -59.8 -0.9 0.9
6 5 14.9 10.9 0.3 0.7
6 6 -60.7 72.7 0.9 0.9
7 0 79.5 0.0 -0.0 0.0
7 1 -77.0 -48.9 -0.1 0.6
7 2 -8.8 -14.4 -0.1 0.5
7 3 59.3 -1.0 0.5 -0.8
7 4 15.8 23.4 -0.1 0.0
7 5 2.5 -7.4 -0.8 -1.0
7 6 -11.1 -25.1 -0.8 0.6
7 7 14.2 -2.3 0.8 -0.2
8 0 23.2 0.0 -0.1 0.0
8 1 10.8 7.1 0.2 -0.2
8 2 -17.5 -12.6 0.0 0.5
8 3 2.0 11.4 0.5 -0.4
8 4 -21.7 -9.7 -0.1 0.4
8 5 16.9 12.7 0.3 -0.5
8 6 15.0 0.7 0.2 -0.6
8 7 -16.8 -5.2 -0.0 0.3
8 8 0.9 3.9 0.2 0.2
9 0 4.6 0.0 -0.0 0.0
9 1 7.8 -24.8 -0.1 -0.3
9 2 3.0 12.2 0.1 0.3
9 3 -0.2 8.3 0.3 -0.3
9 4 -2.5 -3.3 -0.3 0.3
9 5 -13.1 -5.2 0.0 0.2
9 6 2.4 7.2 0.3 -0.1
9 7 8.6 -0.6 -0.1 -0.2
9 8 -8.7 0.8 0.1 0.4
9 9 -12.9 10.0 -0.1 0.1
10 0 -1.3 0.0 0.1 0.0
10 1 -6.4 3.3 0.0 0.0
10 2 0.2 0.0 0.1 -0.0
10 3 2.0 2.4 0.1 -0.2
10 4 -1.0 5.3 -0.0 0.1
10 5 -0.6 -9.1 -0.3 -0.1
10 6 -0.9 0.4 0.0 0.1
10 7 1.5 -4.2 -0.1 0.0
10 8 0.9 -3.8 -0.1 -0.1
10 9 -2.7 0.9 -0.0 0.2
10 10 -3.9 -9.1 -0.0 -0.0
11 0 2.9 0.0 0.0 0.0
11 1 -1.5 0.0 -0.0 -0.0
11 2 -2.5 2.9 0.0 0.1
11 3 2.4 -0.6 0.0 -0.0
11 4 -0.6 0.2 0.0 0.1
11 5 -0.1 0.5 -0.1 -0.0
11 6 -0.6 -0.3 0.0 -0.0
11 7 -0.1 -1.2 -0.0 0.1
11 8 1.1 -1.7 -0.1 -0.0
11 9 -1.0 -2.9 -0.1 0.0
11 10 -0.2 -1.8 -0.1 0.0
11 11 2.6 -2.3 -0.1 0.0
12 0 -2.0 0.0 0.0 0.0
12 1 -0.2 -1.3 0.0 -0.0
12 2 0.3 0.7 -0.0 0.0
12 3 1.2 1.0 -0.0 -0.1
12 4 -1.3 -1.4 -0.0 0.1
12 5 0.6 -0.0 -0.0 -0.0
12 6 0.6 0.6 0.1 -0.0
12 7 0.5 -0.1 -0.0 -0.0
12 8 -0.1 0.8 0.0 0.0
12 9 -0.4 0.1 0.0 -0.0
12 10 -0.2 -1.0 -0.1 -0.0
12 11 -1.3 0.1 -0.0 0.0
12 12 -0.7 0.2 -0.1 -0.1
]]

local A = 6378.137                    -- WGS84 semi-major axis, km
local F = 1 / 298.257223563           -- WGS84 flattening
local E2 = F * (2 - F)
local RE = 6371.2                     -- the model's reference radius, km
local RAD = math.pi / 180

local g, h, gd, hd = {}, {}, {}, {}   -- [n][m]
local norm = {}                       -- [n][m]: Schmidt semi-normalisation, sqrt(2 (n-m)! / (n+m)!) (1 for m = 0)
do
  for n = 0, MAXN do g[n], h[n], gd[n], hd[n], norm[n] = {}, {}, {}, {}, {} end
  for n_, m_, a, b, c, d in COF:gmatch('(%-?%d+) (%-?%d+) (%S+) (%S+) (%S+) (%S+)') do
    local n, m = tonumber(n_), tonumber(m_)
    g[n][m], h[n][m], gd[n][m], hd[n][m] = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
  end
  local fact = { [0] = 1 }
  for i = 1, 2 * MAXN do fact[i] = fact[i - 1] * i end
  for n = 1, MAXN do
    for m = 0, n do norm[n][m] = m == 0 and 1 or math.sqrt(2 * fact[n - m] / fact[n + m]) end
  end
end

-- the model's field at lat / lon (degrees, geodetic), altKm above the ellipsoid, year (decimal): north, east (nT)
local P, dP = {}, {}
for n = 0, MAXN do P[n], dP[n] = {}, {} end
local function field(lat, lon, altKm, year)
  lat = math.max(-89.999, math.min(89.999, lat))   -- (the east part divides by cos(lat): not at the poles)
  local phi, lam = lat * RAD, lon * RAD
  local sp, cp = math.sin(phi), math.cos(phi)
  -- geodetic to geocentric
  local rc = A / math.sqrt(1 - E2 * sp * sp)
  local p, z = (rc + altKm) * cp, (rc * (1 - E2) + altKm) * sp
  local r = math.sqrt(p * p + z * z)
  local phic = math.asin(z / r)
  local t, s = math.sin(phic), math.cos(phic)
  local dt = year - EPOCH
  -- associated Legendre functions of sin(geocentric lat), unnormalised (no Condon-Shortley phase), and their
  -- derivative by latitude: (n+m) P(n-1,m) - n t P(n,m), over cos(lat)
  local x, y, zz = 0, 0, 0
  local pmm = 1
  for m = 0, MAXN do
    if m > 0 then pmm = pmm * (2 * m - 1) * s end
    P[m][m] = pmm
    if m < MAXN then P[m + 1][m] = t * (2 * m + 1) * pmm end
    for n = m + 2, MAXN do P[n][m] = ((2 * n - 1) * t * P[n - 1][m] - (n + m - 1) * P[n - 2][m]) / (n - m) end
    local cm, sm = math.cos(m * lam), math.sin(m * lam)
    for n = math.max(1, m), MAXN do
      local pn = P[n][m]
      local pn1 = n - 1 >= m and P[n - 1][m] or 0
      local dpn = ((n + m) * pn1 - n * t * pn) / s
      local k = norm[n][m] * (RE / r) ^ (n + 2)
      local gg = g[n][m] + gd[n][m] * dt
      local hh = h[n][m] + hd[n][m] * dt
      x = x - k * (gg * cm + hh * sm) * dpn
      y = y + k * m * (gg * sm - hh * cm) * pn / s
      zz = zz - k * (n + 1) * (gg * cm + hh * sm) * pn
    end
  end
  -- from the geocentric frame back to the geodetic one (the vertical tilts by the latitude difference)
  local d = phic - phi
  return x * math.cos(d) - zz * math.sin(d), y
end

-- the declination (degrees, east positive) at lat / lon, altKm (default 0), year (decimal; default now)
-- magnetic bearing = true bearing - declination
function M.declination(lat, lon, altKm, year)
  local x, y = field(lat, lon, altKm or 0, year or M.year())
  return math.atan2(y, x) / RAD
end

-- the decimal year of a unix time (UTC seconds; default now)
function M.year(unix)
  unix = unix or os.time()
  local y = tonumber(os.date('!%Y', unix))
  local y0 = os.time({ year = y, month = 1, day = 1, hour = 0 })
  local y1 = os.time({ year = y + 1, month = 1, day = 1, hour = 0 })
  return y + (unix - y0) / (y1 - y0)
end

-- a true bearing (degrees) as magnetic, 0-360
function M.toMagnetic(trueDeg, lat, lon, year)
  return (trueDeg - M.declination(lat, lon, 0, year)) % 360
end

return M
