-- Frame timing (#106): every part of our per-frame work (core.lua's onUpdate) runs through part(), which
-- - runs it in pcall, so a broken part never stops the others (AGENTS.md: fail loudly, not silently),
-- - logs its error once per message (not every frame) and keeps it for the status line (M.err),
-- - times it: per part, the average and the worst ms per frame over the last full window (WINDOW_S of real time),
--   plus the whole of our onUpdate (beginFrame / endFrame) and the game's own frame time for comparison.
-- The numbers are for the dev page (beamngFlightDev_web, /state.json: frameTimes) and, later, for the frame
-- scheduler's budget: what's left of a frame after the every-frame parts (#106).
-- Times use os.clock(), a high-resolution wall clock in GE Lua (docs/QUIRKS.md).

local M = {}

local WINDOW_S = 1          -- the averages and worst times are over this much real time, then start again

local log = function() end
local order = {}            -- part names, in the order they first ran (the dev page lists them so)
local parts = {}            -- name -> { sum, max, n (frames run this window), err, report = {avgMs, maxMs} }
local frame = { sum = 0, max = 0, dtSum = 0, dtMax = 0, n = 0, t0 = 0, windowAt = 0 }
local report = { windowS = WINDOW_S, parts = {} }

function M.init(logFn) log = logFn or log end

local function get(name)
  local p = parts[name]
  if not p then
    p = { sum = 0, max = 0, n = 0 }
    parts[name] = p
    order[#order + 1] = name
  end
  return p
end

-- results passed straight through (a table + unpack would drop values after a nil)
local function finish(p, name, t0, ok, ...)
  local dt = os.clock() - t0
  p.sum, p.n = p.sum + dt, p.n + 1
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

return M
