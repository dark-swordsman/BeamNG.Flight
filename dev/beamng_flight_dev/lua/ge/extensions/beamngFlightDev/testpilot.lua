-- beamngFlightDev_testpilot (development only, never released; #123): flies scripted test flights through our own
-- autopilot, so a test can run without dark at the controls. A *plan* (a JSON file in dev/testplans/, started with
-- `python3 dev/remote.py plan start <file>`) is a start point and a list of stages:
--
--   start: the plane is first teleported to the map's spawn point (a vehicle reset there, so a reset after the
--          plan lands it on the ground, not wherever it was spawned), then placed in the air at the start's height and heading, BEHIND_KM back from the map's origin
--          along that heading (so it flies across the origin and on to the turn-back radius: a longer straight run
--          before the first turn-back; dark, 2026-12-10), given the start's
--          speed along its nose (a "cruise start": no takeoff), the throttle set, and the autopilot engaged holding
--          that altitude, heading and speed (SPD). If it isn't flying under the autopilot within START_S (autopilot
--          not engaged, damaged, rolled over, falling), the start failed: the vehicle is reset (back to its spawn
--          point, no speed, repaired), the plan stops and a warning shows. Placing: setClusterPosRelRot +
--          applyClusterVelocityScaleAdd, the calls the game's spawn.lua uses (docs/QUIRKS.md, 2026-12-10).
--   stages: each sets autopilot targets on entry, then waits for its end condition:
--          spd (kt, SPD on) or throttle (0..1, SPD off, the lever held there); hdg (deg); alt (ft) with vert 'FLC'
--          (default) or 'VS' (with vs, ft/min), or vert 'ALT' alone (hold where it is).
--          until: { steady = 'ias'|'alt'|'vs'|'hdg', rate = per minute, for_s } (the value's rate of change, over the
--          last RATE_WINDOW_S, stayed under rate for for_s), { reach = 'ias'|'alt'|'hdg', within } (within of the
--          stage's target), { time_s }. max_s: the stage gives up after that long (logged), and the plan goes on.
--
-- Guards, every frame, whatever the stage (tripping one stops the plan; the autopilot then holds the altitude it's at
-- and the start's speed, so the plane keeps flying with nobody at the controls, and the reason is logged and shown):
--   below the profile's protectIas or the plan's min_ias_kt, above max_ias_kt, bank past the profile's tripBank,
--   pitch past tripPitch, below min_alt_ft, damage growing by more than damage_J since the start, the autopilot
--   disconnecting.
-- Turn-back: the physics shakes far from the map's origin (docs/QUIRKS.md), so past radius_km the plane steers back.
--   Not one heading change: a 180 deg turn comes round kilometres to the side, and a bug more than 180 deg away
--   turns the short way, the wrong side (dark, 2026-12-10). The turn's side is chosen once (toward the origin), and
--   each frame the heading bug is set to the bearing to the origin, but at most TURNBACK_LEAD deg past the plane's
--   heading on that side: the autopilot always turns the intended way and aims at the origin as it comes round,
--   which cancels the turn's offset. Rolled out on the bearing to the origin, it keeps that heading (it flies on
--   through the origin and turns back again at the far side) and the stage goes on. The stage's clock is paused
--   during the turn (the turn isn't the stage's test; dark, 2026-12-10; a plan's "turnback_pauses": false keeps it
--   running, so max_s bounds the stage's whole time), its steady timer starts again after it; a
--   turn-back longer than TURNBACK_MAX_S stops the plan. It triggers only heading away from the origin.
--
-- Recording: the flight recorder (#120) runs for the whole plan, labelled with the plan's name, its stage column
-- naming the stage (or 'start', 'turnback'). dev/flightlog.py summarizes each stage.
-- Built for the plain sandbox maps (no BeamNG.Earth: its rebases move the origin).
-- LATER: BeamNG.Earth (the origin moves at each rebase), gear and flaps per profile, a takeoff instead of a cruise start,
-- the stage on the /flight page.
--
-- Runs on game time (paused: waits). One stage at a time, checked once per frame: no loops but over the stage list
-- and the rate window (both capped).

local M = {}

local FT, KT, FPM = 0.3048, 0.514444, 0.00508
local START_S = 30          -- s for a cruise start to be flying under the autopilot
local START_ENGAGE_S = 0.5  -- s after placing before the autopilot is pressed (the flight state catches up)
local DEFAULT_PITCH = 2     -- deg of nose up at the start
local BEHIND_KM = 30        -- km the start is placed back from the origin, against the start heading
local RATE_WINDOW_S = 10    -- s over which a value's rate of change is taken (steady)
local SAMPLE_S = 1          -- s between the samples the rate is taken from
local MAX_SAMPLES = 60
local MAX_STAGES = 100
local TURNBACK_LEAD = 90    -- deg: the most the heading bug leads the plane in a turn-back
local TURNBACK_MAX_S = 300  -- s: a turn-back taking longer stops the plan (the stage's clock is paused meanwhile)
local TURNBACK_DONE_DEG = 5 -- deg: a turn-back is done when the heading is this close to the origin's bearing, wings this level
local GROUND_S = 1          -- s at the spawn point (after the teleport's reset) before the cruise start
local SPD_RETRY_S = 1       -- s between SPD presses while SPD should be on and isn't
local SPD_TRIES = 5         -- presses before giving up (the guards then see the speed)
local DEFAULTS = { min_alt_ft = 2000, damage_J = 500, radius_km = 60, within = { ias = 2, alt = 50, hdg = 2 } }

local run = nil   -- the plan running (see M.start)
local last = nil  -- how the last plan ended: { plan, result, reason }

local function out(level, msg) log(level, 'beamngFlightDev', 'testpilot: ' .. msg) end
local function core() return rawget(_G, 'beamngFlight_core') end
local function recorder() return rawget(_G, 'beamngFlightDev_recorder') end
local function ap(cmd, arg) core().ap(cmd, arg) end
-- the flight state's fields, and the autopilot's state live from its module (the core's copy is taken once a frame,
-- so after a press in this frame it would still show the old modes)
local function state()
  local st = core().getState()
  local apm = package.loaded['beamngFlight/autopilot']
  return st and st.fields or {}, apm and apm.ui() or st and st.ap or {}
end
local function wrap180(d) return (d + 180) % 360 - 180 end
local function vlua(veh, code) veh:queueLuaCommand(code) end

local function setStage(name)
  run.stageName = name
  local r = recorder()
  if r and r.setStage then r.setStage(name) end
end

-- the plane's profile (as the autopilot reads it: planes/<model>.lua, else default.lua)
local function profile(model)
  for _, name in ipairs({ model, 'default' }) do
    local modName = 'beamngFlight/planes/' .. name
    if FS:fileExists('/lua/ge/extensions/' .. modName .. '.lua') then
      package.loaded[modName] = nil
      local ok, p = pcall(require, modName)
      if ok and type(p) == 'table' then return p end
    end
  end
end

-- the plan's values in the units the guards compare (SI where the flight state is)
local function value(name, f)
  if name == 'ias' then return f.ias and f.ias / KT
  elseif name == 'alt' then return f.alt and f.alt / FT
  elseif name == 'vs' then return f.vs and f.vs / FPM
  elseif name == 'hdg' then return f.heading end
end

-- the throttle lever, SPD off (the profile's lever electrics; a lever the game rewrites every frame isn't held)
local function setThrottle(veh, x)
  local t = run.prof.throttle
  if not (t and t.lever) then out('W', 'no throttle lever in the profile: throttle not set'); return end
  if t.rateField then out('W', 'the lever is inside the plane\'s controller: throttle not set, SPD brings it up'); return end
  local parts = {}
  for _, name in ipairs(t.lever) do parts[#parts + 1] = string.format('electrics.values[%q] = %g', name, x) end
  vlua(veh, table.concat(parts, '; '))
  -- LATER: a profile without held = true needs the lever written every frame (or through the input system)
end

-- the plan's stages for the /flight page: name, targets and end condition in words, and how each went (done /
-- gave up / stopped, with its time) so far
local function stageList()
  local list = {}
  for k, st in ipairs(run.plan.stages) do   -- (bounded: MAX_STAGES)
    local what = {}
    if st.spd then what[#what + 1] = 'SPD ' .. st.spd .. ' kt' end
    if st.throttle then what[#what + 1] = string.format('throttle %.0f%%', st.throttle * 100) end
    if st.hdg then what[#what + 1] = 'HDG ' .. st.hdg end
    if st.alt then
      what[#what + 1] = (st.vert or 'FLC') .. ' to ' .. st.alt .. ' ft' .. (st.vert == 'VS' and st.vs and (' at ' .. st.vs .. ' ft/min') or '')
    elseif st.vert == 'ALT' then what[#what + 1] = 'ALT hold' end
    local u = st['until'] or {}
    local untilText = u.time_s and (u.time_s .. ' s')
      or u.reach and ('reach ' .. u.reach)
      or u.steady and string.format('%s steady (%g/min for %d s)', u.steady, u.rate or 1, u.for_s or 30) or ''
    local r = run.results[k]
    list[k] = { name = st.name or ('stage ' .. k), what = table.concat(what, ', '), ['until'] = untilText,
      max_s = st.max_s, result = r and r.how, t = r and r.t }
  end
  return list
end

local function finish(result, reason)
  local r = recorder()
  if r then r.stop() end
  if run.phase == 'stages' and run.i > 0 and not run.results[run.i] then run.results[run.i] = { how = 'stopped', t = run.t } end
  last = { plan = run.plan.name, result = result, reason = reason, file = run.file, stages = stageList() }
  local msg = string.format('plan "%s" %s%s', run.plan.name, result, reason and (': ' .. reason) or '')
  out(result == 'done' and 'I' or 'W', msg)
  ui_message('Test pilot: ' .. msg, 10, 'beamngFlightDevTestpilot', result == 'done' and 'info' or 'warning')
  run = nil
end

-- a guard tripped: the autopilot holds where the plane is, at the start's speed; the plan stops
local function trip(reason)
  local f, a = state()
  pcall(function()
    -- (off, the autopilot still reports its last modes; engaging starts it in ROL / PIT, so then ALT is pressed)
    if not (a.engaged or a.pending) then ap('toggle'); ap('alt')
    elseif a.vert ~= 'ALT' then ap('alt') end
    ap('spdSet', run.plan.start.ias_kt)
    -- SPD: a latched SPD OFF caution takes one press to acknowledge, then one to engage (keepSpd's reason)
    for _ = 1, 2 do   -- (bounded: two presses)
      local _, now = state()
      if not now.at then ap('spd') end
    end
  end)
  finish('stopped', reason)
end

-- a failed cruise start: back to the spawn point, no speed, repaired
local function startFailed(veh, reason)
  vlua(veh, 'obj:requestReset(RESET_PHYSICS)')
  finish('failed to start', reason .. ' (vehicle reset)')
end

-- place the plane: behind the origin (start.behind_km, or at start.x / y) at the start's height, nose on the heading and a little up, at the start's speed
local function place(veh, s)
  local h, p = math.rad(s.hdg or 0), math.rad(s.pitch or DEFAULT_PITCH)
  local dir = vec3(math.sin(h) * math.cos(p), math.cos(h) * math.cos(p), math.sin(p))
  local cur = quatFromDir(veh:getDirectionVector(), veh:getDirectionVectorUp())
  local d = cur:inversed() * quatFromDir(dir, vec3(0, 0, 1))   -- (this order: tried both, 2026-12-10)
  -- TAS for the start's IAS from the standard atmosphere's density; the game's air is thinner (docs/game-air.md), so
  -- IAS comes out a little low and SPD makes it up
  local sigma = (1 - 2.2558e-5 * s.alt_ft * FT) ^ 4.2559
  local tas = s.ias_kt * KT / math.sqrt(math.max(0.1, sigma))
  local ref = veh:getRefNodeId()
  local back = (tonumber(s.behind_km) or BEHIND_KM) * 1000
  local x, y = s.x or -math.sin(h) * back, s.y or -math.cos(h) * back
  veh:setClusterPosRelRot(ref, x, y, s.alt_ft * FT, d.x, d.y, d.z, d.w)
  veh:applyClusterVelocityScaleAdd(ref, 0, dir.x * tas, dir.y * tas, dir.z * tas)
end

local function enterStage(i)
  local st = run.plan.stages[i]
  run.i, run.t, run.steadyT, run.samples, run.sampleIn = i, 0, 0, {}, 0
  setStage(st.name or ('stage ' .. i))
  local f, a = state()
  if st.hdg then ap('hdgSet', st.hdg); if a.lat ~= 'HDG' then ap('hdg') end end
  if st.throttle then
    run.wantSpd = false
    if a.at then ap('spd') end
    setThrottle(getPlayerVehicle(0), st.throttle)
  elseif st.spd then
    ap('spdSet', st.spd)
    run.wantSpd, run.spdTries = true, 0
  end
  if st.alt then
    ap('altSet', st.alt)
    local vert = st.vert or 'FLC'
    if a.vert ~= vert then ap(vert:lower()) end
    -- (after pressing: VS takes the current vertical speed as its bug, so a value set before was overwritten and the
    -- plane held level, 2026-12-10)
    if vert == 'VS' and st.vs then ap('vsSet', st.vs) end
  elseif st.vert == 'ALT' and a.vert ~= 'ALT' then
    ap('alt')
  end
  -- (the speed bug again: pressing FLC with SPD still off takes the current IAS as its bug, so a recovery at 200 kt
  -- from 133 kt held 133, 2026-12-10)
  if st.spd then ap('spdSet', st.spd) end
  out('I', string.format('stage %d/%d: %s', i, #run.plan.stages, run.stageName))
end

local function nextStage()
  if run.i >= #run.plan.stages then return finish('done') end
  enterStage(run.i + 1)
end

-- the stage's end condition: true when met
local function stageDone(st, f, dt)
  local u = st['until'] or {}
  if u.time_s then return run.t >= u.time_s end
  if u.reach then
    local target = ({ ias = st.spd, alt = st.alt, hdg = st.hdg })[u.reach]
    local v = value(u.reach, f)
    if not (target and v) then return false end
    local within = u.within or DEFAULTS.within[u.reach] or 1
    local diff = u.reach == 'hdg' and wrap180(v - target) or v - target
    return math.abs(diff) <= within
  end
  if u.steady then
    run.sampleIn = run.sampleIn - dt
    if run.sampleIn <= 0 then
      run.sampleIn = SAMPLE_S
      local v = value(u.steady, f)
      if v then
        table.insert(run.samples, { t = run.t, v = v })
        if #run.samples > MAX_SAMPLES then table.remove(run.samples, 1) end
      end
    end
    local n = #run.samples
    local old = nil
    for k = n, 1, -1 do   -- (bounded: at most MAX_SAMPLES)
      if run.t - run.samples[k].t >= RATE_WINDOW_S then old = run.samples[k]; break end
    end
    if not old then run.steadyT = 0; return false end
    local now = run.samples[n]
    local dv = now.v - old.v
    if u.steady == 'hdg' then dv = wrap180(dv) end
    local rate = math.abs(dv) / (now.t - old.t) * 60
    run.rate = rate
    if rate <= (u.rate or 1) then run.steadyT = run.steadyT + dt else run.steadyT = 0 end
    return run.steadyT >= (u.for_s or 30)
  end
  return false
end

-- the guards: a reason when one trips
local function guard(f, a)
  local g, lim = run.guards, run.prof.limits or {}
  if not (a.engaged or a.pending) then return 'the autopilot disconnected' end
  local ias = f.ias and f.ias / KT
  if ias and ias < g.min_ias_kt then return string.format('too slow: %.0f kt (min %.0f)', ias, g.min_ias_kt) end
  if ias and ias > g.max_ias_kt then return string.format('too fast: %.0f kt (max %.0f)', ias, g.max_ias_kt) end
  if f.roll and lim.tripBank and math.abs(f.roll) > lim.tripBank then return string.format('bank %.0f deg', f.roll) end
  if f.pitch and lim.tripPitch and math.abs(f.pitch) > lim.tripPitch then return string.format('pitch %.0f deg', f.pitch) end
  if f.alt and f.alt / FT < g.min_alt_ft then return string.format('low: %.0f ft (min %.0f)', f.alt / FT, g.min_alt_ft) end
  local r = recorder()
  local dmg = r and r.latest and tonumber(r.latest().damage_J)
  if dmg and run.damage0 and dmg - run.damage0 > g.damage_J then
    return string.format('damage up %.0f J since the start', dmg - run.damage0)
  end
end

-- the turn-back toward the origin (see the top); true while it's steering
local function turnback(veh, f)
  local p = veh:getPosition()
  local dist = math.sqrt(p.x * p.x + p.y * p.y)
  local R = run.guards.radius_km * 1000
  local hdg = f.heading or 0
  local brg = (math.deg(math.atan2(-p.x, -p.y)) + 360) % 360
  local off = wrap180(brg - hdg)
  if not run.tb then
    -- (only when heading away: rolled out inbound beyond the radius, it just flies in)
    if dist < R or math.abs(off) <= 90 then return false end
    run.tb = { side = off >= 0 and 1 or -1 }
    setStage('turnback')
    local _, a = state()
    if a.lat ~= 'HDG' then ap('hdg') end
    out('I', string.format('turn-back at %.1f km from the origin', dist / 1000))
  end
  if math.abs(off) <= TURNBACK_DONE_DEG and math.abs(f.roll or 90) <= TURNBACK_DONE_DEG then
    -- rolled out on the bearing to the origin: the stage goes on (its clock was paused through the turn; its steady
    -- timer starts again, the turn having disturbed it)
    run.tb = nil
    ap('hdgSet', brg)
    setStage(run.plan.stages[run.i].name or ('stage ' .. run.i))
    run.steadyT, run.samples = 0, {}
    out('I', string.format('turn-back done at %.1f km, inbound %03.0f', dist / 1000, brg))
    return false
  end
  local turn = (brg - hdg) * run.tb.side % 360   -- (degrees still to turn on the chosen side)
  ap('hdgSet', hdg + run.tb.side * math.min(turn, TURNBACK_LEAD))
  return true
end

-- start(plan): plan as a table or JSON text (dev/testplans/README.md has the format). Returns a message.
function M.start(plan)
  if run then return 'a plan is running: stop it first' end
  if type(plan) == 'string' then
    local ok, t = pcall(jsonDecode, plan)
    if not ok or type(t) ~= 'table' then return 'not a plan: ' .. tostring(t) end
    plan = t
  end
  if not core() then return 'beamngFlight_core not loaded' end
  if not recorder() then return 'beamngFlightDev_recorder not loaded' end
  local veh = getPlayerVehicle(0)
  if not veh then return 'no player vehicle' end
  local s = plan.start
  if type(s) ~= 'table' or not tonumber(s.alt_ft) or not tonumber(s.ias_kt) then return 'start needs alt_ft and ias_kt' end
  if type(plan.stages) ~= 'table' or #plan.stages == 0 or #plan.stages > MAX_STAGES then
    return 'stages: 1 to ' .. MAX_STAGES
  end
  local model = veh:getJBeamFilename()
  if plan.model and plan.model ~= model then return 'plan is for ' .. plan.model .. ', the vehicle is ' .. model end
  local prof = profile(model)
  if not prof then return 'no plane profile for ' .. model end
  plan.name = plan.name or 'plan'
  -- guards: the plan's, else from the profile and the plan's speeds
  local gp = plan.guards or {}
  local top = s.ias_kt
  for _, st in ipairs(plan.stages) do top = math.max(top, tonumber(st.spd) or 0) end
  local guards = {
    min_ias_kt = gp.min_ias_kt or ((prof.limits and prof.limits.protectIas or 0) / KT),
    max_ias_kt = gp.max_ias_kt or top * 1.3,
    min_alt_ft = gp.min_alt_ft or DEFAULTS.min_alt_ft,
    damage_J = gp.damage_J or DEFAULTS.damage_J,
    radius_km = gp.radius_km or DEFAULTS.radius_km,
  }
  run = { plan = plan, prof = prof, guards = guards, phase = 'start', t = 0, i = 0, veh = veh:getID(), results = {} }
  -- the autopilot and SPD off first: their buttons toggle, so pressing ALT / HDG / SPD with them already on (a plan
  -- run before, the pilot) switched them off and the start never settled (2026-12-10)
  local _, a = state()
  if a.engaged or a.pending then ap('toggle') end
  if a.at then ap('spd') end
  run.file = recorder().start({ label = plan.name })
  setStage('start')
  -- first back to the map's spawn point (the game's teleport, which resets the vehicle there): a vehicle swapped in
  -- mid-air (core_vehicles.replaceVehicle spawns it where the old one was) kept that place as its reset point, so a
  -- reset after the plan dropped it from the sky (2026-12-10). The cruise start follows a moment later (update),
  -- once the reset has settled.
  local sp = spawn and spawn.pickSpawnPoint and spawn.pickSpawnPoint('player')
  if sp then
    spawn.safeTeleport(veh, sp:getPosition(), quat(sp:getRotation()))
    run.phase = 'ground'
  else
    out('W', 'no spawn point on this map: the reset point stays where the vehicle was')
    if s.throttle then setThrottle(veh, s.throttle) end
    place(veh, s)
  end
  out('I', string.format('plan "%s": start at %d ft, %d kt, heading %d; %d stages', plan.name, s.alt_ft, s.ias_kt,
    s.hdg or 0, #plan.stages))
  return 'started: ' .. plan.name
end

-- skip the stage running (by hand: remote.py plan skip, the /flight page's Skip): it's marked skipped and the next
-- one starts; during the start or a turn-back, nothing (those keep the plane safe)
function M.skip()
  if not run then return 'no plan running' end
  if run.phase ~= 'stages' then return 'not in a stage yet (the start)' end
  if run.tb then return 'turning back: skip after it' end
  out('I', string.format('stage %s skipped by hand after %.0f s', run.stageName, run.t))
  run.results[run.i] = { how = 'skipped', t = run.t }
  nextStage()
  return 'skipped'
end

function M.stop()
  if not run then return 'no plan running' end
  trip('stopped by hand')
  return 'stopped'
end

-- what the stage waits for and how far along it is, in words (for the /flight page and plan status)
local UNIT = { ias = 'kt', alt = 'ft', vs = 'ft/min', hdg = 'deg' }
local function progress(st)
  if run.phase == 'ground' then return 'the start: back to the spawn point first' end
  if run.phase == 'start' then return string.format('the start: flying under the autopilot (%.0f of %d s)', run.t, START_S) end
  if run.tb then return 'turning back toward the origin' end
  local u = st and st['until'] or {}
  if u.time_s then return string.format('time: %.0f of %d s', run.t, u.time_s) end
  local f = state()
  if u.reach then
    local target = ({ ias = st.spd, alt = st.alt, hdg = st.hdg })[u.reach]
    local v = value(u.reach, f)
    if not (target and v) then return 'reach ' .. u.reach .. ': no target or value' end
    local diff = u.reach == 'hdg' and wrap180(target - v) or target - v
    return string.format('reach %s %g: %.0f %s to go (within %g)', u.reach, target, math.abs(diff), UNIT[u.reach],
      u.within or DEFAULTS.within[u.reach] or 1)
  end
  if u.steady then
    return string.format('%s steady: changing %s %s/min (needs %g or less), %.0f of %d s', u.steady,
      run.rate and string.format('%.1f', run.rate) or '?', UNIT[u.steady], u.rate or 1, run.steadyT or 0, u.for_s or 30)
  end
  return ''
end

-- { running, plan, stage, i, n, t, max_s, waiting, progress, rate, steady_s, turnback, file; last } for remote.py
-- plan status and the debug server's /flight page
function M.status()
  if not run then return { running = false, last = last } end
  local st = run.plan.stages[run.i]
  return { running = true, plan = run.plan.name, phase = run.phase, stage = run.stageName, i = run.i,
    n = #run.plan.stages, t = run.t, max_s = run.phase == 'stages' and st and st.max_s or nil,
    waiting = st and st['until'] or nil, progress = progress(st), rate = run.rate, steady_s = run.steadyT,
    turnback = run.tb ~= nil, file = run.file, stages = stageList() }
end

-- SPD on while the plan wants it: pressed until it is. Not one press: with an SPD OFF caution latched (a disconnect
-- before, a reset) the first press only acknowledges it, and the plan flew on at a fixed throttle (2026-12-10).
local function keepSpd(a, dt)
  if not run.wantSpd or a.at then return end
  run.spdIn = (run.spdIn or 0) - dt
  if run.spdIn > 0 then return end
  run.spdTries = (run.spdTries or 0) + 1
  if run.spdTries > SPD_TRIES then
    run.wantSpd = false
    out('W', 'SPD would not come on after ' .. SPD_TRIES .. ' presses')
    return
  end
  run.spdIn = SPD_RETRY_S
  ap('spd')
end

local function update(dt)
  local veh = getPlayerVehicle(0)
  if not veh or veh:getID() ~= run.veh then return finish('stopped', 'the vehicle changed') end
  local f, a = state()
  run.t = run.t + dt
  if run.phase == 'ground' then
    if run.t >= GROUND_S then
      local s = run.plan.start
      if s.throttle then setThrottle(veh, s.throttle) end
      place(veh, s)
      run.phase, run.t = 'start', 0
    end
    return
  end
  if run.phase == 'start' then
    if run.t >= START_ENGAGE_S and not run.pressed then
      run.pressed = true
      local s = run.plan.start
      -- engaged fresh (ROL / PIT; switched off in M.start, but the pilot may have engaged it since), then HDG and ALT.
      -- Not by the modes it reports: off, it still reports its last ones (HDG / ALT left from the plan before, so
      -- nothing was pressed and it never engaged, 2026-12-10).
      ap('hdgSet', s.hdg or 0)
      if a.engaged or a.pending then ap('toggle') end
      ap('toggle'); ap('hdg'); ap('alt')
      ap('spdSet', s.ias_kt)
      run.wantSpd, run.spdTries, run.spdIn = true, 0, 0
    end
    keepSpd(a, dt)
    if run.pressed and a.engaged and a.vert == 'ALT' and f.vs and math.abs(f.vs) < 500 * FPM
        and f.roll and math.abs(f.roll) < 10 and run.t > 5 then
      local r = recorder()
      run.damage0 = r.latest and tonumber(r.latest().damage_J)
      if run.damage0 and run.damage0 > run.guards.damage_J then
        return startFailed(veh, string.format('damaged on placing (%.0f J)', run.damage0))
      end
      run.phase = 'stages'
      out('I', string.format('flying after %.1f s', run.t))
      return enterStage(1)
    end
    -- LATER: after a plan stopped on a pilot-input disconnect, restarting it without respawning the plane failed this
    -- way twice (placed pitching up at ~21 deg/s, the elevator pinned nose down; 2026-12-16, #137); a fresh spawn
    -- flew. Respawn (or fully reset the controls) at the start.
    if run.t > START_S then
      return startFailed(veh, string.format('not flying under the autopilot after %d s (engaged %s, vs %.0f ft/min, bank %.0f)',
        START_S, tostring(a.engaged), (f.vs or 0) / FPM, f.roll or 0))
    end
    return
  end
  keepSpd(a, dt)
  local why = guard(f, a)
  if why then return trip(why) end
  if turnback(veh, f) then
    if run.plan.turnback_pauses ~= false then run.t = run.t - dt end   -- (the stage's clock paused)
    run.tb.t = (run.tb.t or 0) + dt
    if run.tb.t > TURNBACK_MAX_S then return trip(string.format('turn-back not done after %d s', TURNBACK_MAX_S)) end
    return
  end
  local st = run.plan.stages[run.i]
  if stageDone(st, f, dt) then
    out('I', string.format('stage %s done after %.0f s', run.stageName, run.t))
    run.results[run.i] = { how = 'done', t = run.t }
    return nextStage()
  end
  if st.max_s and run.t >= st.max_s then
    out('W', string.format('stage %s gave up after %d s (max_s)', run.stageName, st.max_s))
    run.results[run.i] = { how = 'gave up', t = run.t }
    return nextStage()
  end
end

function M.onUpdate(dtReal, dtSim)
  if not run or not dtSim or dtSim <= 0 then return end
  local ok, err = pcall(update, dtSim)
  if not ok then
    out('E', tostring(err))
    if run then pcall(trip, 'error: ' .. tostring(err)) end
    run = nil
  end
end

function M.onExtensionUnloaded()
  if run then finish('stopped', 'extension unloaded') end
end

return M
