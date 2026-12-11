-- beamngFlight_probe (vehicle VM): measures what only the vehicle VM can (air-relative velocity, air density) plus
-- attitude, and sends it to GE as the 'probe' source (lua/ge/extensions/beamngFlight/sources/probe.lua) ~30 times a
-- second. Loaded by GE into the player's plane; knows nothing else about the mod. Field names and units:
-- lua/ge/extensions/beamngFlight/fields.lua (SI, degrees).
--
-- Uses only the vehicle object (obj:getVelocity / getFlow / getDensityAtNode / getDirectionVector(Up) / getGravity),
-- nothing from the plane mod, so it works for any plane.

local M = {}

local SEND_S = 1 / 30
local G_TAU_S = 0.25        -- smoothing of the load factor (a per-frame velocity difference is noisy)
local SEA_LEVEL_RHO = 1.225

local sqrt, asin, atan2, deg, abs, min, max = math.sqrt, math.asin, math.atan2, math.deg, math.abs, math.min, math.max

local sendIn = 0
local active = false        -- only in a plane (set on load)
local lastVx, lastVy, lastVz = nil, nil, nil
local gLoad = nil
local lastRoll, lastPitch = nil, nil
local rollRate, pitchRate = 0, 0
local lastFx, lastFy, lastFz = nil, nil, nil
local yawRate = 0           -- body yaw rate, deg/s, nose moving right positive (the yaw damper's input, #4)
local RATE_TAU_S = 0.05     -- smoothing of the attitude rates

-- the latest measurement, every frame (nil before the first); also pushed to beamngFlight_ap (the autopilot's inner
-- loops) with each reading, so it never works on a stale or missing one
M.latest = nil
local apErr = nil

-- a number as Lua source; nil for nan / inf (they would break the GE side's parse)
local function num(x)
  if type(x) ~= 'number' or x ~= x or x == math.huge or x == -math.huge then return 'nil' end
  return string.format('%.4f', x)
end

local function measure(dt)
  local f = obj:getDirectionVector()
  local up = obj:getDirectionVectorUp()
  local v = obj:getVelocity()
  local flow = obj:getFlow()

  -- an orthonormal body frame: forward f, right r = f x up, up u = r x f
  local fx, fy, fz = f.x, f.y, f.z
  local fl = sqrt(fx * fx + fy * fy + fz * fz)
  if fl < 1e-6 then return nil end
  fx, fy, fz = fx / fl, fy / fl, fz / fl
  local rx, ry, rz = fy * up.z - fz * up.y, fz * up.x - fx * up.z, fx * up.y - fy * up.x
  local rl = sqrt(rx * rx + ry * ry + rz * rz)
  if rl < 1e-6 then return nil end
  rx, ry, rz = rx / rl, ry / rl, rz / rl
  local ux, uy, uz = ry * fz - rz * fy, rz * fx - rx * fz, rx * fy - ry * fx

  -- velocity through the air (getFlow: the air's own velocity)
  local ax, ay, az = v.x - flow.x, v.y - flow.y, v.z - flow.z
  local aF = ax * fx + ay * fy + az * fz
  local aR = ax * rx + ay * ry + az * rz
  local aU = ax * ux + ay * uy + az * uz
  local tas = sqrt(ax * ax + ay * ay + az * az)
  local rho = obj:getDensityAtNode(0) or SEA_LEVEL_RHO
  local ias = aF * sqrt(max(0, rho) / SEA_LEVEL_RHO)

  -- load factor along the plane's up: (acceleration - gravity) . up / |gravity|
  local gz = obj:getGravity() or -9.81
  if lastVx and dt > 0 and abs(gz) > 1e-3 then
    local accx, accy, accz = (v.x - lastVx) / dt, (v.y - lastVy) / dt, (v.z - lastVz) / dt
    local n = (accx * ux + accy * uy + (accz - gz) * uz) / abs(gz)
    gLoad = gLoad and (gLoad + (n - gLoad) * min(1, dt / G_TAU_S)) or n
  end
  lastVx, lastVy, lastVz = v.x, v.y, v.z

  local slow = tas < 5   -- (AoA and slip mean nothing below ~10 kt: at rest, jitter gives random angles)
  local pitch, roll = deg(asin(max(-1, min(1, fz)))), deg(atan2(-rz, uz))   -- nose up / right wing down positive
  -- rates (deg/s) by difference, the roll's across the +-180 seam
  if lastRoll and dt > 0 then
    local k = min(1, dt / RATE_TAU_S)
    rollRate = rollRate + (((roll - lastRoll + 540) % 360 - 180) / dt - rollRate) * k
    pitchRate = pitchRate + ((pitch - lastPitch) / dt - pitchRate) * k
  end
  lastRoll, lastPitch = roll, pitch
  -- yaw rate about the plane's own vertical axis: how fast the nose swings toward the right wing, the forward
  -- vector's change along the right vector (a heading difference would mix in roll and pitch when banked)
  if lastFx and dt > 0 then
    local dRight = (fx - lastFx) * rx + (fy - lastFy) * ry + (fz - lastFz) * rz
    yawRate = yawRate + (deg(dRight / dt) - yawRate) * min(1, dt / RATE_TAU_S)
  end
  lastFx, lastFy, lastFz = fx, fy, fz
  return {
    ias = ias,
    tas = tas,
    gs = sqrt(v.x * v.x + v.y * v.y),
    vs = v.z,
    pitch = pitch,
    roll = roll,
    rollRate = rollRate,
    pitchRate = pitchRate,
    yawRate = yawRate,
    heading = (deg(atan2(fx, fy)) + 360) % 360,       -- world frame: +y is north only at BeamNG.Earth's anchor
    aoa = not slow and deg(atan2(-aU, aF)) or nil,    -- air from below the nose positive
    slip = not slow and deg(atan2(aR, aF)) or nil,    -- moving right through the air positive
    g = gLoad,
  }
end

local FIELDS = { 'ias', 'tas', 'gs', 'vs', 'pitch', 'roll', 'heading', 'aoa', 'slip', 'g' }

local function updateGFX(dt)
  if not active then return end
  sendIn = sendIn - dt
  local m = measure(dt)
  M.latest = m
  local ap = m and rawget(_G, 'beamngFlight_ap')
  if ap and ap.onProbe then
    local ok, err = pcall(ap.onProbe, m, dt)   -- (a broken autopilot never stops the instruments)
    if not ok and tostring(err) ~= apErr then log('E', 'beamngFlight', 'beamngFlight_ap.onProbe: ' .. tostring(err)) end
    apErr = not ok and tostring(err) or nil
  end
  if sendIn > 0 then return end
  sendIn = SEND_S
  if not m then return end
  local parts = {}
  for i, k in ipairs(FIELDS) do parts[i] = k .. '=' .. num(m[k]) end
  obj:queueGameEngineLua(string.format('if beamngFlight_core then beamngFlight_core.sourceData("probe", %d, {%s}) end',
    obj:getID(), table.concat(parts, ',')))
end

local function onReset()
  lastVx, lastVy, lastVz, gLoad = nil, nil, nil, nil
  lastRoll, lastPitch, rollRate, pitchRate = nil, nil, 0, 0
  lastFx, lastFy, lastFz, yawRate = nil, nil, nil, 0
  M.latest = nil
end

M.updateGFX = updateGFX
M.onReset = onReset
M.onExtensionLoaded = function()
  -- (GE loads us only into what it counts as a plane: the stock airplaneSurfaces, or a model it has a profile for)
  active = true
  onReset()
  log('I', 'beamngFlight', 'probe loaded in vehicle ' .. obj:getID())
end

return M
