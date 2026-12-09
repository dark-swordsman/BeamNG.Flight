-- The frame scheduler (#106): background work that's too long for one frame (rendering speech, searching the
-- airports) is spread over frames, and all of it shares one time budget per frame.
--
-- How it works, in plain words:
-- - A job is work done in steps: step(budget) does about `budget` seconds of work and returns true once it's done.
--   (Or a function run as a coroutine that calls coroutine.yield() often, every few dozen items: M.add wraps it.)
-- - Each job says by when it must be done: its deadline, in seconds from now. Each frame the job with the nearest
--   deadline runs first (earliest-deadline-first scheduling); jobs with far deadlines get what's left, and never wait
--   forever, because their deadline comes closer.
-- - The budget: SOFT_MS per frame for all jobs together. A job whose deadline is within the next frame (or past) may
--   go on up to HARD_MS, to make it; past that it's late: logged, not a stutter.
-- - Pacing (#111): a job due later doesn't need the whole budget now. A paced job gets a slice each frame of about
--   the work it has left over the frames left to its deadline, times PACE_MARGIN, at least MIN_SLICE_MS: so a search
--   due in a second spreads over a few dozen frames instead of taking 3 ms of one. The work left comes from the job's
--   progress (a coroutine yields a number, 0-1, the share done; a step returns it third) and the time it has had so
--   far; a job without progress (pace = true) uses how long its kind took the last times; without either it gets
--   MIN_SLICE_MS until it reports. Its slice used, it's left alone for the frame. Jobs that don't report progress or
--   ask for pace (speech, whose deadlines are tight) take what the budget allows, as before. Near its deadline (within
--   the next frame) any job gets the hard budget.
-- - A job waiting on something from outside (ground heights BeamNG.Earth hands out a few a second, a reply) says so:
--   its step returns 'wait' (a coroutine yields 'wait') and it's left alone for the rest of the frame, so the budget
--   goes to the next job. Its deadline still counts: waiting past it is late, like working past it.
-- - A job has an id; a new job with the same id replaces the old one (a retune makes the old work pointless), and
--   M.cancel(id) drops it.
-- - Every step runs through frametime.part (its own pcall; its time shows on the dev page as 'job: <name>'), with the
--   job's onDone in the same part once it's done. A job that fails (or whose onDone fails) is dropped, its error
--   logged once and handed to its onError.
-- - Deadlines are real time (frames are real), unlike the flight's logic, which uses game time (AGENTS.md): a
--   deadline that comes from the flight is converted when the job is made. While the game is paused, frames go on,
--   and so does the work.
-- Every-frame parts (the flight state, the autopilot, radio reception) aren't jobs: they run every frame, in
-- core.lua, before the jobs.
-- LATER: warn early when a paced job can't make its deadline at the soft budget (the slice it needs is over it),
-- rather than only logging it late.

local M = {}

local frametime = require('beamngFlight/frametime')

local SOFT_MS = 4              -- all jobs together, per frame (docs/SETTINGS.md)
-- LATER: a budget that adapts (dark, 2026-12-09): more while frames are going well, within about 4-8 ms; we only see
-- our own time, not the rest of the frame (rendering, physics, other programs), so a fixed limit until we know how
-- this plays with the rest of BeamNG
local HARD_MS = 8              -- a job about to miss its deadline may go on to this
local MAX_STEPS = 64           -- steps per frame at most (bounded: each step is one call to a job)
local MAX_JOBS = 64            -- jobs waiting at once; more are refused
local PACE_MARGIN = 2          -- a paced job aims to be done by about half way to its deadline
local MIN_SLICE_MS = 0.25      -- the least a paced job gets a frame (and all it gets before its pace is known)
local TYPICAL_KEEP = 0.7       -- how much of the old typical cost a finished job's cost leaves (a moving average)

local log = function() end
local jobs = {}                -- id -> { id, name, due (os.clock time), step, onDone, onError, t0, pace, spent,
                               --   progress, waitFrame, waitWhy }
local typical = {}             -- job name -> its typical cost (s of work), for paced jobs without progress
local nJobs = 0
local stats = { done = 0, late = 0, failed = 0, lastLate = nil }
local frameDt = 1 / 60         -- the last frame's real length (what "within the next frame" means)
local frameNo = 0              -- counts M.update calls (a waiting job is skipped until the next one)

function M.init(logFn) log = logFn or log end

-- a job: { id, name (for the timings; jobs of a kind share it), inS (deadline, s from now), step = function(budget)
-- -> done (true / false, or 'wait': nothing to do until something from outside comes, skip it this frame), result,
-- progress (0-1, optional: paces it); or co = function() ... coroutine.yield() (or yield(progress), or yield('wait'))
-- ... return result end; pace (true: paced by its kind's typical cost when it gives no progress), onDone(result),
-- onError(err) }. Returns true, or false and why it was refused. A job with the id of a waiting one replaces it (keeping its place only if it's the same work).
function M.add(j)
  if type(j) ~= 'table' or j.id == nil then return false, 'a job needs an id' end
  local step = j.step
  if not step and type(j.co) == 'function' then
    -- a coroutine job: resumed until it finishes or the budget is used up (it yields every few items)
    local co = coroutine.create(j.co)
    step = function(budget)
      local stop = os.clock() + budget
      local progress
      for _ = 1, 100000 do   -- (bounded; each resume is a few items of work)
        local ok, r = coroutine.resume(co)
        if not ok then error(r, 0) end
        if coroutine.status(co) == 'dead' then return true, r end
        if r == 'wait' then return 'wait', nil, progress end
        if type(r) == 'number' then progress = r end
        if os.clock() >= stop then return false, nil, progress end
      end
      return false, nil, progress
    end
  end
  if type(step) ~= 'function' then return false, 'a job needs step or co' end
  if not jobs[j.id] then
    if nJobs >= MAX_JOBS then return false, 'too many jobs waiting' end
    nJobs = nJobs + 1
  end
  local now = os.clock()
  jobs[j.id] = { id = j.id, name = j.name or tostring(j.id), due = now + math.max(0, tonumber(j.inS) or 0), step = step,
    onDone = j.onDone, onError = j.onError, t0 = now, pace = j.pace == true, spent = 0 }
  return true
end

-- bring a waiting job's deadline closer (never further): it's needed sooner than first said
function M.hurry(id, inS)
  local j = jobs[id]
  if j then j.due = math.min(j.due, os.clock() + math.max(0, tonumber(inS) or 0)) end
  return j ~= nil
end

function M.has(id) return jobs[id] ~= nil end

function M.cancel(id)
  if jobs[id] then jobs[id], nJobs = nil, nJobs - 1 end
end

-- (only if it's still the one waiting: its own onDone / onError may have cancelled it, or added a new one by its id)
local function remove(j)
  if jobs[j.id] == j then jobs[j.id], nJobs = nil, nJobs - 1 end
end

-- where a paced job's slice ends this frame (now + its slice), or nil for a job that isn't paced
local function paceStop(j, now)
  local p = j.progress
  local left
  if p and p > 0 and j.spent > 0 then
    left = j.spent * (1 - math.min(1, p)) / p
  elseif p or j.pace then
    left = typical[j.name] and math.max(0, typical[j.name] - j.spent)
  else
    return nil
  end
  local slice = MIN_SLICE_MS / 1000
  if left then
    local framesLeft = math.max(1, (j.due - now) / frameDt)
    slice = math.max(slice, left / framesLeft * PACE_MARGIN)
  end
  return now + slice
end

-- every frame, after the every-frame parts: run jobs, nearest deadline first, within the budget
function M.update(dtReal)
  frameDt = tonumber(dtReal) or frameDt
  frameNo = frameNo + 1
  if nJobs == 0 then return end
  local start = os.clock()
  local soft, hard = start + SOFT_MS / 1000, start + HARD_MS / 1000
  for _ = 1, MAX_STEPS do
    local now = os.clock()
    if now >= hard then break end
    -- the nearest deadline (a handful of jobs: a scan is cheaper than keeping a heap)
    local best
    for _, j in pairs(jobs) do
      if j.waitFrame ~= frameNo and (not best or j.due < best.due) then best = j end
    end
    if not best then break end
    -- past the soft budget only for a job whose deadline is this frame or gone
    local urgent = best.due <= now + frameDt
    local stop = urgent and hard or soft
    if now >= stop then break end
    local paced = not urgent and paceStop(best, now)
    if paced and paced < stop then stop = paced else paced = nil end
    -- (the step and, once done, its onDone, timed together: handing over the result is part of the job's cost)
    local ok, done = frametime.part('job: ' .. best.name, function(budget)
      local d, result, progress = best.step(budget)
      if type(progress) == 'number' then best.progress = progress end
      if d == 'wait' then return d end
      if d and best.onDone then best.onDone(result) end
      return d
    end, stop - now)
    best.spent = best.spent + (os.clock() - now)
    if not ok then
      remove(best)
      stats.failed = stats.failed + 1
      if best.onError then pcall(best.onError, done) end
    elseif done == 'wait' then
      best.waitFrame, best.waitWhy = frameNo, 'waiting'
    elseif done then
      remove(best)
      stats.done = stats.done + 1
      if best.pace or best.progress then
        local t = typical[best.name]
        typical[best.name] = t and (t * TYPICAL_KEEP + best.spent * (1 - TYPICAL_KEEP)) or best.spent
      end
      local late = os.clock() - best.due
      if late > 0 then
        stats.late = stats.late + 1
        stats.lastLate = string.format('%s %.0f ms', best.name, late * 1000)
        log('W', string.format('scheduler: %s (%s) done %.0f ms after its deadline', best.name, tostring(best.id),
          late * 1000))
      end
    elseif paced then
      best.waitFrame, best.waitWhy = frameNo, 'paced'   -- (its slice for this frame is used)
    end
  end
end

-- for the dev page: jobs waiting, and how many were done, late or failed since loading
function M.report()
  local waiting = {}
  local now = os.clock()
  for id, j in pairs(jobs) do
    waiting[#waiting + 1] = string.format('%s (%s) due in %.0f ms%s', j.name, tostring(id), (j.due - now) * 1000,
      j.waitFrame and j.waitFrame >= frameNo - 1 and (', ' .. j.waitWhy) or '')
  end
  return { softMs = SOFT_MS, hardMs = HARD_MS, waiting = waiting, done = stats.done, late = stats.late,
    failed = stats.failed, lastLate = stats.lastLate }
end

return M
