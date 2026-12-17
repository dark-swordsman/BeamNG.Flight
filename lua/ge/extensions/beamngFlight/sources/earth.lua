-- Source 'earth': position, altitude and true heading from BeamNG.Earth's modding API (beamngEarth_api, major
-- version 1: api.version, inWorld, rebasing, pose). Only the API, never BeamNG.Earth's internals.

local M = { id = 'earth', name = 'BeamNG.Earth' }

local API_MAJOR = 1
local R = 6371008.8          -- m, as geo.lua
local TRACK_MIN_GS = 2.5   -- m/s (~5 kt): slower than this the track is noise; left out (readers use the heading)
-- The ground's height: past the loaded terrain block BeamNG.Earth answers from a 16 m grid it fetches from its server,
-- nil for a few frames each time the plane enters a new cell (docs/QUIRKS.md), several times a second in flight. So
-- each frame we also ask for the point GROUND_AHEAD_S ahead (the answer ignored: it gets the cells there fetched before
-- we arrive), and hold the last ground height up to GROUND_HOLD_S over a gap, as a real radar altimeter coasts over a
-- brief loss of signal before it flags.
local GROUND_AHEAD_S = 1
local GROUND_HOLD_S = 1

-- A rebase (or any move of the vehicle by BeamNG.Earth) shows up as velocity for one frame: pose()'s ve / vn / vu are
-- the game-engine side's veh:getVelocity(), the frame's change of position, so the frame the vehicle is moved they hold
-- the move itself (game z drops by d^2 / 2R: 0.35 m at 2.2 km read as 10.6 m/s up; ~5 m at 8 km as 30,000 ft/min,
-- which started ALTS 4,000 ft early, #117). The vehicle VM's own velocity doesn't jump. So in a frame whose frame of
-- reference changed (pose()'s anchor) or whose position jumped further than the speed can explain, the last frame's
-- velocities stand in, as an air data computer coasts over one bad sample.
local JUMP_SLACK_M = 50    -- m: a frame's horizontal move past 2 × speed × dt plus this is a move, not flight
local last = nil           -- the last frame's { x, y, ve, vn, vu, anchorLat, anchorLon }

local clock = 0
local groundZ, groundAt = nil, -math.huge   -- the last ground height under the plane (game z) and when
-- frames with a fresh ground height, frames held, the longest hold (s): for the debug page / remote.py
M.groundStats = { fresh = 0, held = 0, longest = 0 }

function M.read(ctx, dt)
  clock = clock + (dt or 0)
  local api = rawget(_G, 'beamngEarth_api')
  if not api then return nil, 'not loaded' end
  local major = api.version()
  if major ~= API_MAJOR then return nil, 'API version ' .. tostring(major) .. ' not supported' end
  if not api.inWorld() then last = nil; return nil, 'not in the BeamNG.Earth level' end
  -- (mid-rebase the vehicle is in the new frame and pose() still in the old one: skip that frame)
  if api.has('rebase') and api.rebasing() then groundZ = nil; return nil, 'rebasing' end   -- (a held z is the old frame's)
  local p = api.pose()
  if not p then return nil, 'no position yet' end
  if p.camera then last = nil; return nil, 'following the camera (map open?)' end
  -- (the frame the vehicle was moved: the last frame's velocities, see JUMP_SLACK_M)
  if p.x and p.y and p.ve and p.vn then
    if last and (p.anchorLat ~= last.anchorLat or p.anchorLon ~= last.anchorLon
        or math.sqrt((p.x - last.x) ^ 2 + (p.y - last.y) ^ 2)
          > 2 * math.sqrt(last.ve * last.ve + last.vn * last.vn) * (dt or 0) + JUMP_SLACK_M) then
      p.ve, p.vn, p.vu = last.ve, last.vn, last.vu
    end
    last = { x = p.x, y = p.y, ve = p.ve, vn = p.vn, vu = p.vu, anchorLat = p.anchorLat, anchorLon = p.anchorLon }
  else last = nil end
  local track
  if p.ve and p.vn and p.ve * p.ve + p.vn * p.vn >= TRACK_MIN_GS * TRACK_MIN_GS then
    track = (math.deg(math.atan2(p.ve, p.vn)) + 360) % 360   -- (ve / vn: east / north, so true)
  end
  -- True vertical speed. The game world is flat and BeamNG.Earth's altitude is h = z + d^2 / 2R (d: distance from its
  -- anchor, the frame's origin; docs/QUIRKS.md), so dh/dt = vz + (position . velocity, horizontal) / R. pose().vu is
  -- vz alone, the flat world's. At 950 m/s with d at 44 km (rebases falling behind) the difference was 6.7 m/s: ALT
  -- held 200-330 ft high and VS read -2000 fpm while climbing (2026-12-05). ve / vn are turned by the frame's small
  -- north correction relative to x / y: negligible here.
  local vsCurv = (p.x and p.y and p.ve and p.vn) and (p.x * p.ve + p.y * p.vn) / R or 0
  -- Height above the terrain (API 1.13, has('groundHeight')): of pose()'s point, the vehicle's position somewhere
  -- inside the plane; core.lua subtracts the plane's zero for the radar altitude. groundHeight is nil until the
  -- ground there is known (ask again next frame). It's bare terrain: no buildings or trees, unlike a real radar.
  local agl
  if p.x and p.y and p.z and api.has('groundHeight') then
    local gz = api.groundHeight(p.x, p.y)
    local gs = M.groundStats
    if type(gz) == 'number' then groundZ, groundAt, gs.fresh = gz, clock, gs.fresh + 1
    elseif groundZ then gs.held, gs.longest = gs.held + 1, math.max(gs.longest, clock - groundAt) end
    if p.ve and p.vn then api.groundHeight(p.x + p.ve * GROUND_AHEAD_S, p.y + p.vn * GROUND_AHEAD_S) end   -- (fetch ahead)
    if groundZ and clock - groundAt <= GROUND_HOLD_S then agl = p.z - groundZ end
  end
  return { lat = p.lat, lon = p.lon, alt = p.alt, heading = p.heading, vs = (p.vu or 0) + vsCurv, vsCurv = vsCurv,
    track = track, agl = agl }
end

return M
