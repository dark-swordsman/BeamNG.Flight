-- The clock and timers (#33), as a real unit's system time and utility page (docs/references/clock.md).
--
-- Clock: the game's own time of day (sim time) by default, the computer's clock (real time) as a setting; the UI
-- picks which and how to show it (UTC, local 24 h, local 12 h). Read a few times a second, as seconds of the day in
-- UTC plus the local offset in hours, for both:
--   sim:  core_environment.getTimeOfDay() gives the LOCAL civil time (`time`: a day fraction, 0 = noon) and the local
--         date; core_solarTimeOfDay.getCivilOffsetHours gives the offset (TimeOfDay.utcOffset when set, as
--         BeamNG.Earth's real sky does, else a guess from the longitude with a DST rule). The game's clock can stand
--         still (`play` off, e.g. BeamNG.Earth's manual time): `running` says so and the UI tags it.
--         Under BeamNG.Earth's Real sky the game's clock is the real one: it runs at real speed and BeamNG.Earth
--         sets it back to real time every 30 s (beamngEarth_sky.sync), so after a pause or slow motion it jumps
--         forward to catch up, and the sun with it. Shown as is, like a real unit's GPS-set clock (#57); the
--         timers below count dtSim, so a pause never adds to them.
--   real: os.time / os.date.
--
-- Timers count game time (the frame's dtSim): they stop while the game is paused and slow down in slow motion, as
-- the flight they time does.
--   Generic timer: a stopwatch counting up from 0, or down from a set time; a countdown that reaches zero carries on
--     counting up. RESET stops it and goes back to the start (the set time, or zero); RESET again clears the set time.
--   Flight timer: time airborne since its reset, counting from lift-off and holding while on the ground.
--   Departure time: the game's clock at the first lift-off since its reset.
-- Everything worked out here is game time (AGENTS.md: the sim is the world); real time is only for display.
-- Airborne: lift-off once the radar altitude (ra, above the wheels once zeroed; else agl) is over LIFTOFF_M; on the
-- ground again once below GROUND_M and slower than GROUND_KT (so a low pass over the runway stays airborne). Needs
-- BeamNG.Earth's height above ground: without it the flight timer and departure time stay off.
-- LATER: the "from power-up" start choice real units offer (power-up = vehicle spawn?), and lift-off from the wheels'
-- ground contact on the vehicle side, which needs no BeamNG.Earth.

local M = {}

local READ_EVERY_S = 0.25
local LIFTOFF_M = 5            -- radar altitude for lift-off (~16 ft)
local GROUND_M = 3             -- below this height and ...
local GROUND_MS = 30 / 1.943844   -- ... this ground speed (30 kt): on the ground again
local DAY = 86400
local MAX_SET_S = DAY - 1      -- the countdown's set time, at most 23:59:59

local log = function() end
local readIn = 0
local sim, real = nil, nil
local timer = { mode = 'up', set = 0, t = 0, dir = 'up', running = false }
local flight = { t = 0, airborne = false }
local dep = nil              -- { sim = the game's UTC, seconds of the day (nil: its offset unknown) }

function M.init(logFn) log = logFn or log end

-- sim time: { utc (seconds of the day, nil when the offset is unknown), offset (h), localS, running }
local function readSim(paused)
  local env, solar = rawget(_G, 'core_environment'), rawget(_G, 'core_solarTimeOfDay')
  if not (env and env.getTimeOfDay) then return nil end
  local tod = env.getTimeOfDay()
  local t = type(tod) == 'table' and tonumber(tod.time)
  if not t then return nil end   -- (no TimeOfDay: the main menu)
  local localS = ((t + 0.5) % 1) * DAY
  local off = solar and solar.getCivilOffsetHours and tonumber(solar.getCivilOffsetHours(tod)) or nil
  return { localS = localS, offset = off, utc = off and (localS - off * 3600) % DAY or nil,
    running = tod.play == true and not paused }
end

local function readReal()
  local now = os.time()
  local l, u = os.date('*t', now), os.date('!*t', now)
  local diff = (l.hour - u.hour) * 3600 + (l.min - u.min) * 60
  if l.day ~= u.day then diff = diff + (((l.year * 400 + l.yday) > (u.year * 400 + u.yday)) and DAY or -DAY) end
  return { utc = now % DAY, offset = diff / 3600, running = true }
end

local function liftOff()
  flight.airborne = true
  if not dep then dep = { sim = sim and sim.utc } end
  log('I', 'clock: lift-off')
end

-- every frame: dtReal paces the clock reads, dtSim runs the timers; f = the flight state's fields
function M.update(dtReal, dtSim, f, paused)
  readIn = readIn - dtReal
  if readIn <= 0 then
    readIn = READ_EVERY_S
    local ok, s = pcall(readSim, paused)
    if not ok then log('E', 'clock: sim time: ' .. tostring(s)) end
    sim = ok and s or nil
    real = readReal()
  end
  local dt = (not paused and tonumber(dtSim)) or 0
  if dt <= 0 then return end

  if timer.running then
    if timer.dir == 'down' then
      timer.t = timer.t - dt
      if timer.t <= 0 then timer.t, timer.dir = -timer.t, 'up' end   -- (zero: counts up from there)
    else
      timer.t = timer.t + dt
    end
  end

  local h = f and (f.ra or f.agl)
  if h then
    if not flight.airborne and h > LIFTOFF_M then liftOff()
    elseif flight.airborne and h < GROUND_M and (f.gs or 0) < GROUND_MS then
      flight.airborne = false
      log('I', 'clock: on the ground; flight time ' .. math.floor(flight.t) .. ' s')
    end
    if flight.airborne then flight.t = flight.t + dt end
  end
  flight.known = h ~= nil
end

-- commands from the UTIL page: 'startStop', 'reset', 'mode' (up / down, while stopped), 'set' seconds (the countdown's
-- start, while stopped), 'resetFlight', 'resetDep'. Returns a message for the MFD, or nil.
function M.command(cmd, arg)
  if cmd == 'startStop' then
    if not timer.running and timer.dir == 'down' and timer.t <= 0 then
      return 'set a countdown time first'
    end
    timer.running = not timer.running
  elseif cmd == 'reset' then
    -- stops, back to the start: the set time for a countdown (also once it has passed zero: real units go to zero
    -- then, which leaves no way back to the countdown but switching modes), zero counting up
    -- Pressed again, stopped at the set time: the set time goes to 0 (a real unit's CLR on the time field).
    if timer.mode == 'down' and not timer.running and timer.dir == 'down' and timer.t == timer.set then timer.set = 0 end
    timer.running, timer.dir = false, timer.mode
    timer.t = timer.mode == 'down' and timer.set or 0
  elseif cmd == 'mode' then
    if timer.running then return 'stop the timer first' end
    timer.mode = timer.mode == 'up' and 'down' or 'up'
    timer.dir = timer.mode
    timer.t = timer.mode == 'down' and timer.set or 0
  elseif cmd == 'set' then
    if timer.running then return 'stop the timer first' end
    timer.set = math.max(0, math.min(MAX_SET_S, math.floor(tonumber(arg) or 0)))
    if timer.mode == 'down' then timer.t, timer.dir = timer.set, 'down' end
  elseif cmd == 'resetFlight' then
    flight.t = 0
  elseif cmd == 'resetDep' then
    -- (real units: the departure time becomes now; ours: now if airborne, else the next lift-off)
    dep = flight.airborne and { sim = sim and sim.utc } or nil
  else
    return 'unknown timer command ' .. tostring(cmd)
  end
end

-- for the flight state (state.clock)
function M.ui()
  return { sim = sim, real = real,
    timer = { mode = timer.mode, dir = timer.dir, t = timer.t, set = timer.set, running = timer.running },
    flight = { t = flight.t, airborne = flight.airborne, known = flight.known }, dep = dep }
end

return M
