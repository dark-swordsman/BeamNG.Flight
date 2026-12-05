-- Source 'earth': position, altitude and true heading from BeamNG.Earth's modding API (beamngEarth_api, major
-- version 1: api.version, inWorld, rebasing, pose). Only the API, never BeamNG.Earth's internals.

local M = { id = 'earth', name = 'BeamNG.Earth' }

local API_MAJOR = 1
local TRACK_MIN_GS = 2.5   -- m/s (~5 kt): slower than this the track is noise; left out (readers use the heading)

function M.read()
  local api = rawget(_G, 'beamngEarth_api')
  if not api then return nil, 'not loaded' end
  local major = api.version()
  if major ~= API_MAJOR then return nil, 'API version ' .. tostring(major) .. ' not supported' end
  if not api.inWorld() then return nil, 'not in the BeamNG.Earth level' end
  -- (mid-rebase the vehicle is in the new frame and pose() still in the old one: skip that frame)
  if api.has('rebase') and api.rebasing() then return nil, 'rebasing' end
  local p = api.pose()
  if not p then return nil, 'no position yet' end
  if p.camera then return nil, 'following the camera (map open?)' end
  local track
  if p.ve and p.vn and p.ve * p.ve + p.vn * p.vn >= TRACK_MIN_GS * TRACK_MIN_GS then
    track = (math.deg(math.atan2(p.ve, p.vn)) + 360) % 360   -- (ve / vn: east / north, so true)
  end
  return { lat = p.lat, lon = p.lon, alt = p.alt, heading = p.heading, vs = p.vu, track = track }
end

return M
