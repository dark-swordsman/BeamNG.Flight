-- beamngFlight_ap (vehicle VM): the autopilot's inner loops and its output to the controls (docs/feature-specs/
-- autopilot.md). GE (lua/ge/extensions/beamngFlight/autopilot.lua) engages it with a plane profile and sends targets
-- ~30 Hz: a bank angle, and a pitch or a vertical speed. Every frame this turns them into aileron and elevator
-- commands from beamngFlight_probe's attitude and ADDS them to electrics.aileron / elevator. That happens in the
-- extensions' updateGFX hook, which lua/vehicle/main.lua runs after controller.updateGFX (airplaneSurfaces writes
-- stick + trim there) and before hydros.updateGFX (which moves the surfaces): the pilot's input and trim stay in.

local M = {}

local TARGET_TIMEOUT_S = 0.5   -- no targets from GE for this long: disconnect (GE Lua reloaded or stuck)
local TRACE_S = 0.5            -- trace line in the log this often while engaged (for tuning)
local CMD_TAU_S = 0.15         -- low-pass on the commands: the probe's attitude, rates and AoA carry frame-to-frame
                               -- jitter (jbeam flex, gusts) that the PID passed straight to the surfaces (CL-215's
                               -- elevator buzzed under AP, 2026-12-04)
local IAS_RATE_TAU_S = 1.0     -- smoothing of the airspeed trend used by the low speed protection

local abs, min, max, asin, deg = math.abs, math.min, math.max, math.asin, math.deg

local engaged = false
local prof = nil
local tgt = nil                -- { roll = deg, mode = 'pitch' | 'vs' | 'none', value = deg | m/s }
local tgtAge = 0
local iRoll, iPitch = 0, 0     -- integrators (in command units)
local ail, ele = 0, 0          -- commands now (after rate limiting), in "positive = right / nose up" terms
local ailF, eleF = 0, 0        -- command targets after the low-pass
local lastIas, iasRate = nil, 0
local traceIn = 0

local function clamp(x, lo, hi) return min(hi, max(lo, x)) end

local function report(kind, msg)
  obj:queueGameEngineLua(string.format('if beamngFlight_core then beamngFlight_core.apReport(%d, %q, %q) end',
    obj:getID(), kind, msg or ''))
end

local function stop(reason, tell)
  if not engaged then return end
  engaged, tgt, ail, ele = false, nil, 0, 0
  log('I', 'beamngFlight', 'ap: disengaged: ' .. tostring(reason))
  if tell then report('off', reason) end
end

-- ---- called by GE ---------------------------------------------------------------------------------

function M.engage(profile)
  prof = profile
  engaged, tgt, tgtAge, traceIn = true, nil, 0, 0
  iRoll, iPitch, ail, ele, ailF, eleF, lastIas, iasRate = 0, 0, 0, 0, 0, 0, nil, 0
  log('I', 'beamngFlight', 'ap: engaged with profile ' .. tostring(profile and profile.name))
  report('on', '')
end

function M.disengage(reason) stop(reason or 'GE', false) end

function M.setTargets(roll, mode, value)
  tgt = { roll = roll, mode = mode, value = value }
  tgtAge = 0
end

-- ---- every frame ----------------------------------------------------------------------------------

local function updateGFX(dt)
  if not engaged or dt <= 0 then return end
  tgtAge = tgtAge + dt
  if tgtAge > TARGET_TIMEOUT_S then return stop('no targets from the game (GE Lua reloaded?)', true) end
  local probe = rawget(_G, 'beamngFlight_probe')
  local m = probe and probe.latest
  if not m then return stop('no attitude from beamngFlight_probe', true) end
  if not tgt then return end
  local L, G = prof.limits, prof.gains
  if m.ias then
    if lastIas then iasRate = iasRate + ((m.ias - lastIas) / dt - iasRate) * min(1, dt / IAS_RATE_TAU_S) end
    lastIas = m.ias
  end

  -- disconnects
  if abs(input.aileron or 0) > L.override or abs(input.elevator or 0) > L.override then
    return stop('pilot input', true)
  end
  if abs(m.roll) > L.tripBank or abs(m.pitch) > L.tripPitch then
    return stop(string.format('attitude out of limits (bank %.0f°, pitch %.0f°)', m.roll, m.pitch), true)
  end
  if (m.ias or 0) < L.stopIas then   -- (landed, crashed, or falling: not a flight any more)
    return stop(string.format('airspeed too low (%.0f kt)', (m.ias or 0) * 1.943844), true)
  end

  -- bank -> aileron
  local rollT = clamp(tgt.roll or 0, -L.bank, L.bank)
  local eR = rollT - m.roll
  iRoll = clamp(iRoll + eR * dt * G.roll.ki, -L.integrator, L.integrator)
  local ailT = clamp(G.roll.kp * eR - G.roll.kd * (m.rollRate or 0) + iRoll, -L.authority, L.authority)

  -- pitch (or vertical speed -> pitch) -> elevator
  local eleT, pitchT = 0, nil
  if tgt.mode == 'pitch' or tgt.mode == 'vs' then
    if tgt.mode == 'vs' then
      -- the pitch that flies this VS: its flight path angle at this TAS, plus the AoA we fly at, plus a correction
      local fpa = deg(asin(clamp(tgt.value / max(m.tas or 1, 1), -1, 1)))
      pitchT = fpa + (m.aoa or 0) + G.vs.kp * (tgt.value - m.vs)
    else
      pitchT = tgt.value
    end
    -- low speed protection: cap the pitch at the current pitch plus speed.kp deg per m/s of predicted speed above
    -- protectIas (the speed speed.kd seconds ahead on the current trend). Below it the nose goes down, above it
    -- may rise again. The trend term damps it: on speed alone the nose moved in proportion to the speed error and
    -- the plane rocked slowly around protectIas (2026-12-04). Far above protectIas the cap never binds.
    local margin = (m.ias or 0) - L.protectIas + (G.speed.kd or 0) * iasRate
    pitchT = min(pitchT, m.pitch + G.speed.kp * margin)
    pitchT = clamp(pitchT, L.pitchDown, L.pitchUp)
    local eP = pitchT - m.pitch
    iPitch = clamp(iPitch + eP * dt * G.pitch.ki, -L.integrator, L.integrator)
    eleT = clamp(G.pitch.kp * eP - G.pitch.kd * (m.pitchRate or 0) + iPitch, -L.authority, L.authority)
  end

  -- low-pass and rate limit, then add to what airplaneSurfaces wrote (stick + trim)
  local k = min(1, dt / CMD_TAU_S)
  ailF, eleF = ailF + (ailT - ailF) * k, eleF + (eleT - eleF) * k
  local step = L.rate * dt
  ail = ail + clamp(ailF - ail, -step, step)
  ele = ele + clamp(eleF - ele, -step, step)
  electrics.values.aileron = (electrics.values.aileron or 0) + prof.rollSign * ail
  if prof.pitchSign then electrics.values.elevator = (electrics.values.elevator or 0) + prof.pitchSign * ele end

  traceIn = traceIn - dt
  if traceIn <= 0 then
    traceIn = TRACE_S
    log('I', 'beamngFlight', string.format(
      'ap: bank %.1f>%.1f rate %.1f ail %.3f iR %.3f | pitch %.1f>%s rate %.1f ele %.3f iP %.3f | vs %.1f>%s ias %.0f (%+.1f/s)',
      m.roll, rollT, m.rollRate or 0, ail, iRoll, m.pitch, pitchT and string.format('%.1f', pitchT) or '-',
      m.pitchRate or 0, ele, iPitch, m.vs or 0, tgt.mode == 'vs' and string.format('%.1f', tgt.value) or '-',
      (m.ias or 0) * 1.943844, iasRate * 1.943844))
  end
end

M.updateGFX = updateGFX
M.onReset = function() stop('vehicle reset', true) end
M.onExtensionUnloaded = function() stop('unloaded', false) end

return M
