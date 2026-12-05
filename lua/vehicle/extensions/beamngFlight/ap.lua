-- beamngFlight_ap (vehicle VM): the autopilot's inner loops and its output to the controls (docs/feature-specs/
-- autopilot.md). GE (lua/ge/extensions/beamngFlight/autopilot.lua) engages it with a plane profile and sends targets
-- ~30 Hz: a bank angle, and a pitch or a vertical speed. Every frame this turns them into aileron and elevator
-- commands from beamngFlight_probe's attitude and ADDS them to electrics.aileron / elevator. That happens in the
-- extensions' updateGFX hook, which lua/vehicle/main.lua runs after controller.updateGFX (airplaneSurfaces writes
-- stick + trim there) and before hydros.updateGFX (which moves the surfaces): the pilot's input and trim stay in.

local M = {}

local TARGET_TIMEOUT_S = 0.5   -- no targets from GE for this long: disconnect (GE Lua reloaded or stuck)
local TRACE_S = 0.5            -- trace line in the log this often while engaged (for tuning)

local abs, min, max, asin, deg = math.abs, math.min, math.max, math.asin, math.deg

local engaged = false
local prof = nil
local tgt = nil                -- { roll = deg, mode = 'pitch' | 'vs' | 'none', value = deg | m/s }
local tgtAge = 0
local iRoll, iPitch = 0, 0     -- integrators (in command units)
local ail, ele = 0, 0          -- commands now (after rate limiting), in "positive = right / nose up" terms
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
  iRoll, iPitch, ail, ele = 0, 0, 0, 0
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
    -- low speed protection: below protectIas never raise the nose, lower it by speed.kp deg per m/s short
    if (m.ias or 0) < L.protectIas then
      pitchT = min(pitchT, m.pitch - G.speed.kp * (L.protectIas - m.ias))
    end
    pitchT = clamp(pitchT, L.pitchDown, L.pitchUp)
    local eP = pitchT - m.pitch
    iPitch = clamp(iPitch + eP * dt * G.pitch.ki, -L.integrator, L.integrator)
    eleT = clamp(G.pitch.kp * eP - G.pitch.kd * (m.pitchRate or 0) + iPitch, -L.authority, L.authority)
  end

  -- rate limit, then add to what airplaneSurfaces wrote (stick + trim)
  local step = L.rate * dt
  ail = ail + clamp(ailT - ail, -step, step)
  ele = ele + clamp(eleT - ele, -step, step)
  electrics.values.aileron = (electrics.values.aileron or 0) + prof.rollSign * ail
  if prof.pitchSign then electrics.values.elevator = (electrics.values.elevator or 0) + prof.pitchSign * ele end

  traceIn = traceIn - dt
  if traceIn <= 0 then
    traceIn = TRACE_S
    log('I', 'beamngFlight', string.format(
      'ap: bank %.1f>%.1f rate %.1f ail %.3f iR %.3f | pitch %.1f>%s rate %.1f ele %.3f iP %.3f | vs %.1f>%s ias %.0f',
      m.roll, rollT, m.rollRate or 0, ail, iRoll, m.pitch, pitchT and string.format('%.1f', pitchT) or '-',
      m.pitchRate or 0, ele, iPitch, m.vs or 0, tgt.mode == 'vs' and string.format('%.1f', tgt.value) or '-',
      (m.ias or 0) * 1.943844))
  end
end

M.updateGFX = updateGFX
M.onReset = function() stop('vehicle reset', true) end
M.onExtensionUnloaded = function() stop('unloaded', false) end

return M
