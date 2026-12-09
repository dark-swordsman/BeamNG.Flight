-- Frame timing (#106): every part of our per-frame work (core.lua's onUpdate) runs through part(), which
-- - runs it in pcall, so a broken part never stops the others (AGENTS.md: fail loudly, not silently),
-- - logs its error once per message (not every frame) and keeps it for the status line (M.err),
-- - times it: per part, the average and the worst ms per frame over the last full window (WINDOW_S of real time),
--   plus the whole of our onUpdate (beginFrame / endFrame) and the game's own frame time for comparison.
-- The last FRAMES_KEPT frames are kept one by one too (M.frames), for the dev page's frame chart.
-- The numbers are for the dev tools' debug page (/state.json: frameTimes); the frame scheduler (scheduler.lua) runs
-- each job's steps through M.part too, so its jobs show beside the every-frame parts (#106, #111).
-- Times use os.clock(), a high-resolution wall clock in GE Lua (docs/QUIRKS.md).

local M = {}

local WINDOW_S = 1          -- the averages and worst times are over this much real time, then start again

local FRAMES_KEPT = 600     -- frames kept one by one for the dev page's chart (10 s at 60 fps)

local log = function() end
local order = {}            -- part names, in the order they first ran (the dev page lists them so)
local parts = {}            -- name -> { sum, max, n (frames run this window), err, report = {avgMs, maxMs} }
local frame = { sum = 0, max = 0, dtSum = 0, dtMax = 0, n = 0, t0 = 0, windowAt = 0 }
local report = { windowS = WINDOW_S, parts = {} }
-- the kept frames, a ring: ring[seq % FRAMES_KEPT + 1] = { seq, game ms, ours ms, part 1 ms, part 2 ms, ... } (parts
-- in `order`; 0 when a part didn't run). The tables are reused, so keeping them costs no garbage.
local ring, seq = {}, 0

function M.init(logFn) log = logFn or log end

local function get(name)
  local p = parts[name]
  if not p then
    p = { sum = 0, max = 0, n = 0, frame = 0 }   -- (frame: its time this frame)
    parts[name] = p
    order[#order + 1] = name
  end
  return p
end

-- results passed straight through (a table + unpack would drop values after a nil)
local function finish(p, name, t0, ok, ...)
  local dt = os.clock() - t0
  p.sum, p.n, p.frame = p.sum + dt, p.n + 1, p.frame + dt
  if dt > p.max then p.max = dt end
  if ok then
    p.err = nil
    return true, ...
  end
  local e = tostring((...))
  if e ~= p.err then log('E', name .. ': ' .. e) end   -- (once per message)
  p.err = e
  return false, e
end

-- run f(...) as part `name`: true, f's results; or false, the error (logged once per message)
function M.part(name, f, ...)
  return finish(get(name), name, os.clock(), pcall(f, ...))
end

-- part name's current error, nil when its last run went fine
function M.err(name)
  local p = parts[name]
  return p and p.err
end

function M.beginFrame() frame.t0 = os.clock() end

-- end of our onUpdate: adds up the frame, and every WINDOW_S of real time makes a new report
function M.endFrame(dtReal)
  local now = os.clock()
  local dt = now - frame.t0
  frame.sum, frame.n = frame.sum + dt, frame.n + 1
  if dt > frame.max then frame.max = dt end
  dtReal = tonumber(dtReal) or 0
  frame.dtSum = frame.dtSum + dtReal
  if dtReal > frame.dtMax then frame.dtMax = dtReal end
  seq = seq + 1
  local r = ring[seq % FRAMES_KEPT + 1]
  if not r then r = {}; ring[seq % FRAMES_KEPT + 1] = r end
  r[1], r[2], r[3] = seq, dtReal * 1000, dt * 1000
  for i = 1, #order do
    local p = parts[order[i]]
    r[i + 3], p.frame = p.frame * 1000, 0
  end
  for i = #order + 4, #r do r[i] = nil end   -- (bounded: the parts list only grows, so this rarely runs)
  if now - frame.windowAt < WINDOW_S then return end
  frame.windowAt = now
  local n = frame.n
  -- averages are per frame of the window (a part that skipped frames counts them as 0)
  local list = {}
  for i = 1, #order do
    local name = order[i]
    local p = parts[name]
    list[i] = { name = name, avgMs = p.sum / n * 1000, maxMs = p.max * 1000, err = p.err }
    p.sum, p.max, p.n = 0, 0, 0
  end
  report = {
    windowS = WINDOW_S,
    frames = n,
    ours = { avgMs = frame.sum / n * 1000, maxMs = frame.max * 1000 },   -- all of our onUpdate
    game = { avgMs = frame.dtSum / n * 1000, maxMs = frame.dtMax * 1000 },   -- the whole frame (dtReal)
    parts = list,
  }
  frame.sum, frame.max, frame.dtSum, frame.dtMax, frame.n = 0, 0, 0, 0, 0
end

-- the last full window's times (see endFrame)
function M.report() return report end

-- the kept frames after frame number `since` (all kept ones when it's older): { names = part names, frames = {
-- { seq, game ms, ours ms, part ms... }, ... } oldest first }
function M.frames(since)
  since = tonumber(since) or 0
  local out = {}
  for s = math.max(since + 1, seq - FRAMES_KEPT + 1, 1), seq do
    local r = ring[s % FRAMES_KEPT + 1]
    local c = {}
    for i = 1, #r do c[i] = r[i] end
    out[#out + 1] = c
  end
  return { names = order, frames = out }
end

return M
