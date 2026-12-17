-- beamngFlightDev_rebaselog (development only, never released; #117): what the vertical speed and the other
-- velocities do around a BeamNG.Earth rebase, frame by frame. Keeps the last PRE frames; when a rebase starts
-- (api.rebasing()) or ends (onBeamNGEarthRebased) it logs those and every frame for POST_S after, to beamng.log
-- (tag beamngFlightDev, "rebaselog:"). Nothing runs until loaded.
--
--   python3 dev/remote.py lua 'extensions.load("beamngFlightDev_rebaselog")'
--   python3 dev/remote.py lua 'return beamngFlightDev_rebaselog.count'      -- rebases seen
--
-- Columns: t (game s, our own sum of dtSim), dt, rb (api.rebasing()), z (game z), alt (Earth's, m), vu (pose().vu),
-- gev (veh:getVelocity() z, GE), vehv (the vehicle VM's obj:getVelocity() z, a frame late), fvs (core's f.vs) and
-- the source it came from, gs, trk (track, deg), ias (m/s), x, y (game).

local M = { count = 0 }

local PRE = 20
local POST_S = 2.5

local t = 0
local ring, ringN = {}, 0
local postUntil = -1
local vehVz = nil

local function out(msg) log('I', 'beamngFlightDev', 'rebaselog: ' .. msg) end

-- from the vehicle VM, one frame behind
function M.veh(vz) vehVz = vz end

local function row(dt)
  local api = rawget(_G, 'beamngEarth_api')
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not (api and veh) then return nil end
  local p = api.pose and api.pose()
  local v = veh:getVelocity()
  local st = beamngFlight_core and beamngFlight_core.getState()
  local f = st and st.fields or {}
  local from = st and st.from or {}
  local rb = api.has and api.has('rebase') and api.rebasing() and 1 or 0
  veh:queueLuaCommand('obj:queueGameEngineLua("if beamngFlightDev_rebaselog then beamngFlightDev_rebaselog.veh(" .. obj:getVelocity().z .. ") end")')
  return string.format('t=%.3f dt=%.4f rb=%d z=%.2f alt=%.2f vu=%.2f gev=%.2f vehv=%s fvs=%s(%s) gs=%s trk=%s ias=%s x=%.0f y=%.0f',
    t, dt, rb, p and p.z or 0 / 0, p and p.alt or 0 / 0, p and p.vu or 0 / 0, v.z,
    vehVz and string.format('%.2f', vehVz) or '-', f.vs and string.format('%.2f', f.vs) or '-', tostring(from.vs),
    f.gs and string.format('%.1f', f.gs) or '-', f.track and string.format('%.1f', f.track) or '-', f.ias and string.format('%.1f', f.ias) or '-',
    p and p.x or 0 / 0, p and p.y or 0 / 0)
end

local function trigger(why)
  if t > postUntil then
    out('---- ' .. why .. ' (rebase ' .. (M.count + 1) .. '), the ' .. ringN .. ' frames before:')
    for i = 1, ringN do out(ring[i]) end
    M.count = M.count + 1
  else
    out('---- ' .. why)
  end
  ring, ringN = {}, 0
  postUntil = t + POST_S
end

local wasRebasing = false
function M.onUpdate(dtReal, dtSim)
  local dt = dtSim or 0
  t = t + dt
  local ok, r = pcall(row, dt)
  if not ok then out('error: ' .. tostring(r)); return end
  if not r then return end
  local api = rawget(_G, 'beamngEarth_api')
  local rb = api and api.has('rebase') and api.rebasing() or false
  if rb and not wasRebasing then trigger('rebasing') end
  wasRebasing = rb
  if t <= postUntil then out(r); return end
  ringN = ringN + 1
  ring[ringN] = r
  if ringN > PRE then table.remove(ring, 1); ringN = PRE end
end

function M.onBeamNGEarthRebased() trigger('onBeamNGEarthRebased') end

return M
