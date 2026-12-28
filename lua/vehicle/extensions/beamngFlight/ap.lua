-- beamngFlight_ap (vehicle VM): the autopilot's inner loops and its output to the controls (docs/feature-specs/
-- autopilot.md). GE (lua/ge/extensions/beamngFlight/autopilot.lua) engages it with a plane profile and sends targets
-- ~30 Hz: a bank angle, and a pitch or a vertical speed. Every frame this turns them into aileron and elevator
-- commands from beamngFlight_probe's attitude (pushed by the probe each frame: onProbe), in one standard form (positive = right wing down / nose up, fractions
-- of full travel), and the plane profile's `controls` maps them onto what this plane reads (see applyControls). That
-- happens in the extensions' updateGFX hook, which lua/vehicle/main.lua runs after controller.updateGFX (a flight
-- controller writes stick + trim there) and before hydros.updateGFX (which moves the surfaces): the pilot's input and
-- trim stay in.
--
-- The auto-throttle (SPD) is a separate function, as on real aircraft (docs/references/autopilot.md): GE engages it
-- with atEngage and sends it a speed ~30 Hz (setSpeed); it runs with the autopilot on or off, and an autopilot
-- disconnect leaves it running. It stops on SPD (GE), the pilot moving the throttle, airspeed below stopIas (landed),
-- a vehicle reset, or no speed from GE for TARGET_TIMEOUT_S; each automatic stop is reported ('atOff').
--
-- The yaw damper (YD, #4) is separate too, as on real units (docs/references/autopilot.md, "Yaw damper and turn
-- coordination"): GE engages it with ydEngage (the autopilot's AP button engages it as well, or its own YD button)
-- and keeps it alive with ydKeep ~30 Hz; it runs with the autopilot on or off, for planes whose profile gives a
-- yawSign. It works the rudder only: the yaw rate (how fast the nose swings sideways) through a washout, a filter
-- that passes swings and lets a steady turn through without fighting it, damps the side-to-side wobble (Dutch roll);
-- the sideslip (air coming from one side) pushes the rudder toward that side, coordinating turns. Both are scaled
-- down with the square of the airspeed above the profile's yawRefIas, as an airliner's yaw damper is, since the
-- rudder's bite grows with the square of the speed. The pilot's own rudder input stays in and doesn't disconnect it.
-- It stops on YD (GE), airspeed below stopIas (landed), a vehicle reset, or no keep-alive from GE for
-- TARGET_TIMEOUT_S; each automatic stop is reported ('ydOff').

local M = {}

local TARGET_TIMEOUT_S = 0.5   -- no targets from GE for this long: disconnect (GE Lua reloaded or stuck)
local PROBE_TIMEOUT_S = 1.0    -- no reading from the probe for this long: disconnect (the probe pushes every frame)
-- Log lines while engaged: a detailed trace twice a second only while Mod Dev Tools' "Autopilot trace" switch is on
-- (M.setTrace; for tuning), else one line every SUMMARY_S with the window's largest errors and commands. Twice a
-- second all flight filled beamng.log's 15000-line cap, and the game then cut older lines (soak test, 2026-12-06).
local TRACE_S = 0.5
local SUMMARY_S = 30
local CMD_TAU_S = 0.15         -- low-pass on the commands: the probe's attitude, rates and AoA carry frame-to-frame
                               -- jitter (jbeam flex, gusts) that the PID passed straight to the surfaces (CL-215's
                               -- elevator buzzed under AP, 2026-12-04)
local IAS_RATE_TAU_S = 1.0     -- smoothing of the airspeed trend used by the low speed protection

local abs, min, max, asin, deg = math.abs, math.min, math.max, math.asin, math.deg

-- The interpretation layer: a profile's `controls` says how this plane takes roll and pitch (planes/default.lua).
-- Default: the stock airplaneSurfaces, which rewrites electrics.aileron / elevator every frame from stick and trim,
-- so we add on top and read the pilot from input.*.
local DEFAULT_CONTROLS = { roll = 'aileron', pitch = 'elevator', held = false }

local engaged = false
local probeAge = 0             -- since the probe's last reading
local confirmed = false        -- told GE 'on': only once the first reading after engaging has arrived
local prof = nil
local tgt = nil                -- { roll = deg, mode = 'pitch' | 'vs' | 'ias' | 'none', value = deg | m/s | m/s IAS,
                               --   spd = m/s (SPD), dir = +1 / -1 (FLC: climb / descend), thr = 'CLB' / 'IDLE' }
local tgtAge = 0
local iRoll, iPitch = 0, 0     -- integrators (in command units)
local ail, ele = 0, 0          -- commands now (after rate limiting), in "positive = right / nose up" terms
local ailF, eleF = 0, 0        -- command targets after the low-pass
local lastIas, iasRate = nil, 0
local traceIn = 0
local trace = false            -- detailed trace on (M.setTrace)
local win = { roll = 0, pitch = 0, ail = 0, ele = 0 }   -- largest |error| / |command| since the last summary line
local SATURATED_S = 3          -- a command pinned at the profile's authority this long: tell the pilot (real autopilots
                               -- show an out-of-trim caution instead of failing quietly)
local satFor = { roll = 0, pitch = 0 }
local ctl = DEFAULT_CONTROLS
-- auto-throttle (SPD): holds an indicated airspeed with the plane's throttle lever (profile.throttle: the electrics
-- that hold the lever, its range, what shows the pilot moving it). Moving the throttle disconnects SPD only.
local DEFAULT_SPEED_GAINS = { kp = 0.04, ki = 0.008, kd = 0.08 }   -- throttle per m/s of IAS error, per m/s-second,
                                                                   -- per m/s² of speed trend (damping: without it SPD
                                                                   -- overshot a 20 kt change, 2026-12-05)
-- SPD flies on its own, smoother airspeed: IAS jitters a few kt frame to frame (gusts in getFlow, jbeam flex), and
-- the 1 s trend above swung +-2 kt/s at steady speed, so kd moved the lever 0.11-0.40 every half second (2026-12-05).
-- Two stages, as real auto-throttles filter speed before acting on it: low-pass the IAS, then take the trend from the
-- filtered IAS and smooth that too. The ~2 s of lag doesn't matter to a loop that settles over tens of seconds.
local SPD_IAS_TAU_S = 1.5
local SPD_TREND_TAU_S = 1.5
local THROTTLE_RATE = 0.25                               -- the most the lever moves per second
local at = { on = false, lever = 0, i = 0, thr = false }   -- on: the loop has started (lever state valid); thr: the
                                                         -- lever is being driven to full / idle (FLC)
local atProf = nil             -- the profile SPD was engaged with (nil: SPD off)
local atTgt, atAge = nil, 0    -- { spd = m/s, thr = 'CLB' / 'IDLE' / nil }, and its age
local atTraceIn = 0
-- FLC (flight level change): pitch holds an airspeed. The pitch target is the current pitch plus kp degrees per m/s of
-- IAS above the target, plus kd seconds of the IAS trend (nose up slows the plane; the trend term damps it, as in the
-- low speed protection). Starting values, to be tuned in game; a profile can set gains.flc.
local DEFAULT_FLC_GAINS = { kp = 0.5, kd = 3 }
-- the yaw damper (YD). Its defaults, for a profile with a yawSign but no gains.yaw: kr rudder per deg/s of washed-out
-- yaw rate, ks rudder per degree of sideslip (fractions of full travel, at yawRefIas and below), washout s (about 2 s
-- in the references: NASA TM X-62,094, and TN D-5818's band-pass); yawAuthority, the most rudder it uses.
local DEFAULT_YAW_GAINS = { kr = 0.05, ks = 0, washout = 2 }
local DEFAULT_YAW_AUTHORITY = 0.3
local ydProf, ydCtl = nil, nil -- the profile YD was engaged with and its controls (nil: YD off)
local ydAge = 0                -- since GE's last keep-alive
local yd = { rud = 0, rudF = 0, low = nil, rW = 0, added = 0, written = nil, sat = 0, traceIn = 0,
             win = { slip = 0, rud = 0 } }
-- yd.low: the yaw rate's slow part (a low-pass at the washout's time constant; rate - low = washed out); yd.added:
-- what we added to the rudder's electric last frame; yd.written: the value we left in it.
-- The rudder's electric may or may not be rewritten every frame, and that can change mid-flight: the game writes
-- `<input>_input` electrics (the Strato's rudder_input) only for inputs that have had an event, and a plane's rudder
-- has none until the pilot first touches it (docs/QUIRKS.md). Added onto a value nobody rewrites, our command piled
-- up frame after frame and swung the Strato through +-20 deg of sideslip (2026-12-10). So we keep what we wrote:
-- still there next frame, nobody rewrote it, and our addition comes out first. (Held controls: always.)
local added = { roll = 0, pitch = 0 }      -- what we added to each electric last frame (held controls)
local written = {}                         -- the values we left there (controls.fields)
local surface = { roll = 0, pitch = 0 }    -- where the surfaces stood at engage (controls.surface)
local pilotRef = { roll = 0, pitch = 0 }   -- the pilot's value at engage (held controls)

local function clamp(x, lo, hi) return min(hi, max(lo, x)) end

local function report(kind, msg)
  obj:queueGameEngineLua(string.format('if beamngFlight_core then beamngFlight_core.apReport(%d, %q, %q) end',
    obj:getID(), kind, msg or ''))
end

-- the controller named by controls.controller (Arrow's dm_aircraft), or nil
local function ctlController()
  return ctl.controller and controller.getController(ctl.controller) or nil
end

-- The stick value of axis a ('roll' / 'pitch') where this plane keeps it: an electric, or with controls.fields a field
-- of its controller (AN-22, Su-35: aileronaxis / elevatoraxis, set by a stick's binding only when it moves; at exactly
-- 0 their controllers take the keys' fields instead, so while we fly, 0 goes in as a hair above it).
local function getStick(a)
  if not ctl.fields then return electrics.values[ctl[a]] or 0 end
  local c = ctlController()
  return c and tonumber(c[ctl[a]]) or 0
end
local function setStick(a, v)
  if not ctl.fields then electrics.values[ctl[a]] = v; return end
  local c = ctlController()
  if c then c[ctl[a]] = v end
end

-- the value the pilot has set on axis a: held controls keep our last addition in them (with controls.fields: unless the
-- pilot's stick has overwritten it since)
local function pilotValue(a)
  local v = getStick(a)
  if ctl.fields and v ~= written[a] then return v end
  return ctl.held and v - added[a] or v
end

local function stop(reason, tell)
  if not engaged then return end
  -- held controls: take our last addition back out, so the surfaces go back to where the pilot left them
  if ctl.held then
    for _, a in ipairs({ 'roll', 'pitch' }) do
      if ctl[a] and (ctl.fields or electrics.values[ctl[a]]) then setStick(a, pilotValue(a)) end
    end
    added, written = { roll = 0, pitch = 0 }, {}
  end
  local c = ctlController()
  for _, f in ipairs(ctl.holdFields or {}) do if c then c[f] = false end end
  engaged, tgt, ail, ele = false, nil, 0, 0
  log('I', 'beamngFlight', 'ap: disengaged: ' .. tostring(reason))
  if tell then report('off', reason) end
end

-- ---- called by GE ---------------------------------------------------------------------------------

-- the pilot moving the controls: true and which. Default: the stick and keys (input.*); held controls: the value
-- moved since engage; plus any controller fields the profile names (controls.pilotFields).
local function pilotMoved(override)
  if ctl.held then
    for _, a in ipairs({ 'roll', 'pitch' }) do
      if abs(pilotValue(a) - pilotRef[a]) > override then return true end
    end
  elseif abs(input.aileron or 0) > override or abs(input.elevator or 0) > override then
    return true
  end
  local c = ctlController()
  for _, f in ipairs(ctl.pilotFields or {}) do
    if c and abs(tonumber(c[f]) or 0) > override then return true end
  end
  return false
end

-- write our roll / pitch commands (standard form) to the plane's controls
local function applyControls(roll, pitch)
  local c = ctlController()
  for _, f in ipairs(ctl.holdFields or {}) do if c then c[f] = true end end   -- (e.g. dm_aircraft: hands off the electrics)
  local out = { roll = prof.rollSign * roll, pitch = prof.pitchSign and prof.pitchSign * pitch or nil }
  for _, a in ipairs({ 'roll', 'pitch' }) do
    if out[a] then
      local add = out[a] + surface[a]
      local v = pilotValue(a) + add
      if ctl.fields and v == 0 then v = 1e-6 end
      setStick(a, v)
      added[a], written[a] = add, v
    end
  end
end

-- the lever's range; on a throttle axis (throttle.axisField) up to axisMax, where the plane scales the axis (the Su-35
-- multiplies it by 1.1, so 0.99 there would light its afterburner)
local function throttleRange(t)
  local c = t.axisMax and controller.getController(t.controller)
  if c and (tonumber(c[t.axisField]) or 0) ~= 0 then return t.min or 0, t.axisMax end
  return t.min or 0, t.max or 1
end

-- the lever's position now (the first electric named)
local function leverNow(t)
  local c = t.rateField and controller.getController(t.controller)
  local axis = c and t.axisField and tonumber(c[t.axisField]) or 0
  if axis ~= 0 then return axis end
  return tonumber(electrics.values[t.lever[1]]) or 0
end

-- Put the lever at x. Most planes: write its electrics. With throttle.rateField (AN-22, Su-35) the lever is inside the
-- plane's controller: keys move it by a field that says how fast (-1..1), so we do too, faster the further off it is;
-- when a throttle axis has set axisField, the controller takes that instead, and so do we.
local LEVER_RATE_GAIN = 5   -- 1/s-ish: low enough not to hunt at the AN-22's fastest "throttle input speed" (x4)
local function setLever(t, x)
  local c = t.rateField and controller.getController(t.controller)
  if not c then
    for _, name in ipairs(t.lever) do electrics.values[name] = x end
  elseif t.axisField and (tonumber(c[t.axisField]) or 0) ~= 0 then
    at.axis = max(x, 0.001)
    c[t.axisField] = at.axis
  else
    at.rate = clamp((x - leverNow(t)) * LEVER_RATE_GAIN, -1, 1)
    c[t.rateField] = at.rate
  end
end

-- SPD off: the lever stays where SPD left it, as a real auto-throttle leaves the levers (no thrust jump). tell: report
-- it to GE (an automatic disconnect; GE shows the SPD OFF caution)
local function atStop(reason, tell)
  if not atProf then return end
  local t = atProf.throttle
  local c = t and t.rateField and controller.getController(t.controller)
  if c and c[t.rateField] == at.rate then c[t.rateField] = 0 end   -- (ours still: stop the lever where it is)
  atProf, atTgt, at.on, at.thr = nil, nil, false, false
  log('I', 'beamngFlight', 'ap: SPD off: ' .. tostring(reason))
  if tell ~= false then report('atOff', reason) end
end

-- the pilot moving the throttle: any of the profile's pilot electrics or controller fields away from zero; and with
-- throttle.held (nothing but the pilot and us writes the lever, e.g. a throttle axis bound straight to it), the lever
-- no longer where we left it last frame. A throttle axis only sends a value when it moves, so before this it set the
-- lever once and SPD put it straight back (737-100, 2026-12-10). Moving the throttle disconnects SPD, as with the keys.
local HELD_LEVER_TOLERANCE = 0.01
local function throttlePilot(t)
  local rc = t.rateField and controller.getController(t.controller)
  if rc then
    local rate, axis = tonumber(rc[t.rateField]) or 0, t.axisField and tonumber(rc[t.axisField]) or 0
    return (rate ~= at.rate and abs(rate) > 0.05) or (axis ~= at.axis and abs(axis - (at.axis or 0)) > HELD_LEVER_TOLERANCE)
  end
  if t.held and at.on and abs(leverNow(t) - at.lever) > HELD_LEVER_TOLERANCE then return true end
  for _, e in ipairs(t.pilot or {}) do if abs(tonumber(electrics.values[e]) or 0) > 0.05 then return true end end
  local c = t.controller and controller.getController(t.controller)
  for _, f in ipairs(t.pilotFields or {}) do if c and abs(tonumber(c[f]) or 0) > 0.05 then return true end end
  return false
end

-- FLC with SPD on (THR): the lever to full power climbing ('CLB') or idle descending ('IDLE'), rate limited, as an
-- airliner's auto-throttle does in a flight level change.
-- LATER: a climb power below full (per profile) for planes that shouldn't climb at full power
local function throttleTo(dt, m, thr)
  local t = atProf.throttle
  if not (t and t.lever) then return end
  if not at.on then at.on, at.lever = true, leverNow(t) end
  at.thr = true
  if throttlePilot(t) then return atStop('pilot throttle') end
  local lo, hi = throttleRange(t)
  local step = THROTTLE_RATE * dt
  at.lever = at.lever + clamp((thr == 'CLB' and hi or lo) - at.lever, -step, step)
  setLever(t, at.lever)
end

-- one step of the speed loop: PI on IAS, starting from the lever where the pilot left it, rate limited
local function speedHold(dt, m, spd)
  local t = atProf.throttle
  if not (t and t.lever) then return end
  if at.thr then at.on, at.thr = false, false end   -- (back from THR: start again from where the lever is)
  if not at.on then
    at.on, at.lever, at.i = true, leverNow(t), 0
    at.base = at.lever
    at.ias, at.trend = m.ias or 0, 0
    log('I', 'beamngFlight', string.format('ap: SPD on, lever at %.2f', at.lever))
  end
  if throttlePilot(t) then return atStop('pilot throttle') end
  local lo, hi = throttleRange(t)
  local G = atProf.gains and atProf.gains.speedHold or DEFAULT_SPEED_GAINS
  local prev = at.ias
  at.ias = at.ias + ((m.ias or 0) - at.ias) * min(1, dt / SPD_IAS_TAU_S)
  at.trend = at.trend + ((at.ias - prev) / dt - at.trend) * min(1, dt / SPD_TREND_TAU_S)
  local e = spd - at.ias
  local kd = G.kd or DEFAULT_SPEED_GAINS.kd
  -- anti-windup: no integrating further into a pinned lever. With the bug 140 kt under the speed in a climb, the lever
  -- sat at idle for 40 s while the integral kept growing, and the throttle only came back 21 kt below the bug (dipped
  -- to 27 under, 2026-12-05)
  local raw = at.base + G.kp * e + at.i - kd * at.trend
  if not ((raw <= lo and e < 0) or (raw >= hi and e > 0)) then
    at.i = clamp(at.i + e * G.ki * dt, lo - hi, hi - lo)
  end
  local want = clamp(at.base + G.kp * e + at.i - kd * at.trend, lo, hi)
  local step = THROTTLE_RATE * dt
  at.lever = at.lever + clamp(want - at.lever, -step, step)
  setLever(t, at.lever)
end

-- the rudder's electric now, without what YD added to it (see yd.written)
local function ydPilot()
  local v = electrics.values[ydCtl.yaw] or 0
  if ydCtl.held or v == yd.written then return v - yd.added end
  return v
end

-- YD off: our addition comes back out of the rudder, so it goes back to where the pilot has it. tell: report it to
-- GE (an automatic stop)
local function ydStop(reason, tell)
  if not ydProf then return end
  local v = electrics.values[ydCtl.yaw]
  if v and (ydCtl.held or v == yd.written) then electrics.values[ydCtl.yaw] = v - yd.added end
  ydProf, ydCtl, yd.added, yd.written = nil, nil, 0, nil
  log('I', 'beamngFlight', 'ap: YD off: ' .. tostring(reason))
  if tell then report('ydOff', reason) end
end

-- YD on with this profile (its controls.yaw, yawSign, yawRefIas, gains.yaw, limits.yawAuthority)
function M.ydEngage(profile)
  if not (profile and profile.yawSign) then return report('ydOff', 'no yawSign in the profile') end
  local c = profile.controls or DEFAULT_CONTROLS
  ydProf, ydCtl, ydAge = profile, { yaw = c.yaw or 'rudder', held = c.held }, 0
  yd.rud, yd.rudF, yd.low, yd.rW, yd.added, yd.written, yd.sat, yd.traceIn = 0, 0, nil, 0, 0, nil, 0, 0
  yd.win = { slip = 0, rud = 0 }
  log('I', 'beamngFlight', 'ap: YD on with profile ' .. tostring(profile.name) .. ' (' .. ydCtl.yaw .. ')')
end

function M.ydDisengage(reason) ydStop(reason or 'GE', false) end

-- GE's keep-alive while YD is on
function M.ydKeep() ydAge = 0 end

function M.engage(profile)
  prof = profile
  ctl = profile and profile.controls or DEFAULT_CONTROLS
  added, written, surface = { roll = 0, pitch = 0 }, {}, { roll = 0, pitch = 0 }
  -- keys that move a surface and leave it there (AN-22): fly on from where it stands, so engaging doesn't jerk it
  for a, name in pairs(ctl.surface or {}) do
    if getStick(a) == 0 then surface[a] = tonumber(electrics.values[name]) or 0 end
  end
  pilotRef = { roll = pilotValue('roll'), pitch = pilotValue('pitch') }
  engaged, tgt, tgtAge, traceIn, probeAge, confirmed = true, nil, 0, 0, 0, false
  win = { roll = 0, pitch = 0, ail = 0, ele = 0 }
  iRoll, iPitch, ail, ele, ailF, eleF, lastIas, iasRate = 0, 0, 0, 0, 0, 0, nil, 0
  satFor = { roll = 0, pitch = 0 }
  log('I', 'beamngFlight', 'ap: engaged with profile ' .. tostring(profile and profile.name) .. ', waiting for the probe')
end

function M.disengage(reason) stop(reason or 'GE', false) end

-- the detailed trace on / off (Mod Dev Tools pushes it every second while on, so it survives a vehicle Lua reload)
function M.setTrace(on)
  on = on == true
  if on ~= trace then trace, traceIn, atTraceIn = on, 0, 0 end
end

-- SPD on with this profile (its throttle mapping, gains.speedHold, limits.stopIas); the speed comes with setSpeed
function M.atEngage(profile)
  if not (profile and profile.throttle and profile.throttle.lever) then return report('atOff', 'no throttle mapping') end
  atProf, atTgt, atAge, atTraceIn = profile, nil, 0, 0
  at.on, at.thr = false, false   -- (the loop starts from wherever the lever is)
  local t = profile.throttle
  local c = t.rateField and controller.getController(t.controller)
  at.rate, at.axis = 0, c and t.axisField and tonumber(c[t.axisField]) or 0
  log('I', 'beamngFlight', 'ap: SPD engaged with profile ' .. tostring(profile.name))
end

function M.atDisengage(reason) atStop(reason or 'GE', false) end

-- spd: the IAS to hold (m/s); thr: FLC with the AP, 'CLB' / 'IDLE' (the lever to full / idle) instead
function M.setSpeed(spd, thr)
  atTgt = { spd = spd, thr = thr }
  atAge = 0
end

-- spd: the IAS to hold with the throttle (m/s), or nil for no auto-throttle
-- dir: FLC's direction (+1 climb, -1 descend)
function M.setTargets(roll, mode, value, dir)
  tgt = { roll = roll, mode = mode, value = value, dir = dir or 0 }
  tgtAge = 0
end

-- ---- every frame ----------------------------------------------------------------------------------

-- the yaw damper's part of a trace line
local function ydTrace()
  if not ydProf then return '' end
  return string.format(' | YD rud %.3f wo %.1f', yd.rud, yd.rW)
end

-- the yaw damper, each probe reading while YD is on (autopilot on or off); see the top of this file. Standard form:
-- positive = nose right: right rudder against air from the right (slip > 0), left against the nose swinging right.
local function ydFly(m, dt)
  local L = ydProf.limits
  if (m.ias or 0) < (L.stopIas or 0) then
    return ydStop(string.format('airspeed too low (%.0f kt)', (m.ias or 0) * 1.943844), true)
  end
  local Y = ydProf.gains and ydProf.gains.yaw or DEFAULT_YAW_GAINS
  local auth = L.yawAuthority or DEFAULT_YAW_AUTHORITY
  local r = m.yawRate or 0
  yd.low = yd.low and yd.low + (r - yd.low) * min(1, dt / (Y.washout or DEFAULT_YAW_GAINS.washout)) or r
  yd.rW = r - yd.low
  local ref = ydProf.yawRefIas or L.minIas
  local scale = min(1, (ref / max(m.ias or ref, 1)) ^ 2)
  local want = clamp(scale * ((Y.ks or 0) * (m.slip or 0) - (Y.kr or 0) * yd.rW), -auth, auth)
  -- low-pass and rate limit, as the autopilot's commands
  yd.rudF = yd.rudF + (want - yd.rudF) * min(1, dt / CMD_TAU_S)
  local step = (L.rate or 1) * dt
  yd.rud = yd.rud + clamp(yd.rudF - yd.rud, -step, step)
  local out = ydProf.yawSign * yd.rud
  local v = ydPilot() + out
  electrics.values[ydCtl.yaw] = v
  yd.added, yd.written = out, v
  -- out of authority: tell the pilot once, as for the other controls
  if abs(yd.rud) >= auth * 0.98 then
    yd.sat = yd.sat + dt
    if yd.sat >= SATURATED_S and yd.sat - dt < SATURATED_S then
      report('warn', string.format('YD: rudder at its limit (%.0f%% %s)', auth * 100, yd.rud > 0 and 'right' or 'left'))
    end
  else
    yd.sat = 0
  end
  yd.win.slip, yd.win.rud = max(yd.win.slip, abs(m.slip or 0)), max(yd.win.rud, abs(yd.rud))
  if not engaged then   -- (the AP's trace carries YD's part while it's engaged)
    yd.traceIn = yd.traceIn - dt
    if yd.traceIn <= 0 then
      yd.traceIn = trace and TRACE_S or SUMMARY_S
      log('I', 'beamngFlight', string.format('ap: YD alone | slip %.1f yaw %.1f%s | max: slip %.1f rud %.3f',
        m.slip or 0, m.yawRate or 0, ydTrace(), yd.win.slip, yd.win.rud))
      yd.win = { slip = 0, rud = 0 }
    end
  end
end

-- the auto-throttle's part of a trace line
local function atTrace()
  if not (atProf and atTgt and at.on) then return '' end
  if at.thr then return string.format(' | THR %s lever %.2f', tostring(atTgt.thr), at.lever) end
  return string.format(' | spd %.0f ias~ %.1f (%+.2f/s) thr %.2f i %.2f', (atTgt.spd or 0) * 1.943844,
    (at.ias or 0) * 1.943844, (at.trend or 0) * 1.943844, at.lever, at.i)
end

-- the auto-throttle, each probe reading while SPD is on (autopilot on or off)
local function atFly(m, dt)
  if not atTgt then return end
  if (m.ias or 0) < (atProf.limits and atProf.limits.stopIas or 0) then
    return atStop(string.format('airspeed too low (%.0f kt)', (m.ias or 0) * 1.943844))
  end
  if atTgt.thr then throttleTo(dt, m, atTgt.thr) elseif atTgt.spd then speedHold(dt, m, atTgt.spd) end
  if not engaged then   -- (the AP's trace carries SPD's part while it's engaged)
    atTraceIn = atTraceIn - dt
    if atTraceIn <= 0 and atProf then
      atTraceIn = trace and TRACE_S or SUMMARY_S
      log('I', 'beamngFlight', string.format('ap: SPD alone | ias %.0f%s', (m.ias or 0) * 1.943844, atTrace()))
    end
  end
end

-- The control law, run by the probe with each new reading (M.onProbe): the attitude it flies on is always this
-- frame's, whichever extension the game updates first, and engaging can't run ahead of the probe's first reading.
local function fly(m, dt)
  if not tgt then return end
  local L, G = prof.limits, prof.gains
  if m.ias then
    if lastIas then iasRate = iasRate + ((m.ias - lastIas) / dt - iasRate) * min(1, dt / IAS_RATE_TAU_S) end
    lastIas = m.ias
  end

  -- disconnects
  if pilotMoved(L.override) then return stop('pilot input', true) end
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
  if tgt.mode == 'pitch' or tgt.mode == 'vs' or tgt.mode == 'ias' then
    if tgt.mode == 'vs' then
      -- the pitch that flies this VS: its flight path angle at this TAS, plus the AoA we fly at, plus a correction
      local fpa = deg(asin(clamp(tgt.value / max(m.tas or 1, 1), -1, 1)))
      pitchT = fpa + (m.aoa or 0) + G.vs.kp * (tgt.value - m.vs)
    elseif tgt.mode == 'ias' then
      -- FLC: nose up when faster than the target (or speeding up), down when slower. Never away from the altitude
      -- bug: climbing, the nose stays at or above the pitch that holds level flight; descending, at or below. That
      -- pitch is the VS law's for 0 ft/min (AoA plus a correction from the vertical speed), so a plane sinking in a
      -- climb is pulled back up: with the AoA alone the pitch loop lagged and a gust left it sinking 350 fpm
      -- (2026-12-06).
      local F = G.flc or DEFAULT_FLC_GAINS
      pitchT = m.pitch + (F.kp or DEFAULT_FLC_GAINS.kp) * ((m.ias or 0) - tgt.value + (F.kd or DEFAULT_FLC_GAINS.kd) * iasRate)
      local level = (m.aoa or 0) - G.vs.kp * (m.vs or 0)
      if tgt.dir > 0 then pitchT = max(pitchT, level) elseif tgt.dir < 0 then pitchT = min(pitchT, level) end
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

  -- low-pass and rate limit, then onto the plane's controls
  local k = min(1, dt / CMD_TAU_S)
  ailF, eleF = ailF + (ailT - ailF) * k, eleF + (eleT - eleF) * k
  local step = L.rate * dt
  ail = ail + clamp(ailF - ail, -step, step)
  ele = ele + clamp(eleF - ele, -step, step)
  applyControls(ail, ele)

  -- out of authority: the loop asks for more than the profile allows (limits.authority / integrator)
  for axis, cmd in pairs({ roll = ail, pitch = ele }) do
    if abs(cmd) >= L.authority * 0.98 then
      satFor[axis] = satFor[axis] + dt
      if satFor[axis] >= SATURATED_S and satFor[axis] - dt < SATURATED_S then
        report('warn', string.format('%s at its limit (%.0f%% %s): the plane needs more than the profile allows',
          axis == 'pitch' and 'elevator' or 'aileron', L.authority * 100, axis == 'pitch' and (cmd > 0 and 'nose up' or 'nose down') or (cmd > 0 and 'right' or 'left')))
      end
    else
      satFor[axis] = 0
    end
  end

  win.roll, win.ail, win.ele = max(win.roll, abs(rollT - m.roll)), max(win.ail, abs(ail)), max(win.ele, abs(ele))
  if pitchT then win.pitch = max(win.pitch, abs(pitchT - m.pitch)) end
  traceIn = traceIn - dt
  if traceIn <= 0 then
    traceIn = trace and TRACE_S or SUMMARY_S
    local summary = ''
    if not trace then
      summary = string.format(' | max: bank err %.1f pitch err %.1f ail %.3f ele %.3f', win.roll, win.pitch, win.ail, win.ele)
      win = { roll = 0, pitch = 0, ail = 0, ele = 0 }
    end
    log('I', 'beamngFlight', string.format(
      'ap: bank %.1f>%.1f rate %.1f ail %.3f iR %.3f | pitch %.1f>%s rate %.1f ele %.3f iP %.3f | vs %.1f>%s ias %.0f (%+.1f/s)%s',
      m.roll, rollT, m.rollRate or 0, ail, iRoll, m.pitch, pitchT and string.format('%.1f', pitchT) or '-',
      m.pitchRate or 0, ele, iPitch, m.vs or 0, tgt.mode == 'vs' and string.format('%.1f', tgt.value)
        or tgt.mode == 'ias' and string.format('ias %.0f%s', tgt.value * 1.943844, tgt.dir > 0 and '^' or 'v') or '-',
      (m.ias or 0) * 1.943844, iasRate * 1.943844,
      ydTrace() .. atTrace()) .. summary)
  end
end

-- from beamngFlight_probe, every frame it has a reading
function M.onProbe(m, dt)
  if dt <= 0 then return end
  if engaged then
    probeAge = 0
    if not confirmed then
      confirmed = true
      log('I', 'beamngFlight', 'ap: first probe reading: on')
      report('on', '')
    end
    fly(m, dt)
  end
  if ydProf then ydFly(m, dt) end
  if atProf then atFly(m, dt) end
end

-- the watchdog: GE's targets and the probe's readings must keep coming
local function updateGFX(dt)
  if dt <= 0 then return end
  if atProf then
    atAge = atAge + dt
    if atAge > TARGET_TIMEOUT_S then atStop('no speed from the game (GE Lua reloaded?)') end
  end
  if ydProf then
    ydAge = ydAge + dt
    if ydAge > TARGET_TIMEOUT_S then ydStop('no keep-alive from the game (GE Lua reloaded?)', true) end
  end
  if not engaged then return end
  tgtAge, probeAge = tgtAge + dt, probeAge + dt
  if tgtAge > TARGET_TIMEOUT_S then return stop('no targets from the game (GE Lua reloaded?)', true) end
  if probeAge > PROBE_TIMEOUT_S then return stop('no attitude from beamngFlight_probe', true) end
end

M.updateGFX = updateGFX
M.onReset = function() stop('vehicle reset', true); atStop('vehicle reset'); ydStop('vehicle reset', true) end
M.onExtensionUnloaded = function() stop('unloaded', false); atStop('unloaded', false); ydStop('unloaded', false) end

return M
