-- The navigator (docs/feature-specs/navigation.md, milestone 4): the flight plan, the active leg, and per frame the
-- numbers everything else reads (DTK, XTK, distance, ETE, CDI scale). Like real units: direct-to makes a new active
-- leg from the present position and never touches the autopilot; the autopilot follows the active leg only in NAV.
-- Legs are great circles; the next leg becomes active early by the turn's lead distance (fly-by waypoints).

local M = {}

local geo = require('beamngFlight/geo')
local planfiles = require('beamngFlight/planfiles')

local NM = 1852
local TURN_BANK = 25          -- deg: the bank the turn anticipation assumes (the autopilot's usual limit)
local G = 9.81
local CDI_ENR, CDI_TERM = 2 * NM, 1 * NM   -- full-scale deflection en route / terminal (common GPS scaling)
local TERM_RADIUS = 30 * NM   -- terminal scaling within this of the plan's first or last airport
-- No sequencing without a trusted position, as a real unit holds its leg while its position isn't valid. Not trusted:
-- for FIX_HOLD_S after a vehicle change or respawn (the new vehicle's sources settle: one respawn with a long frame
-- read as passing every leg at once, #79), and after a frame whose position or ground speed is impossible for a plane
-- (a teleport). The leg's numbers still show; only the move to the next leg waits.
local FIX_HOLD_S = 2
local MAX_GS = 400            -- m/s (about 780 kt): faster than any BeamNG plane flies
local JUMP_SLACK = 50         -- m: a frame's move may exceed MAX_GS * dt by this much (position noise)

local SAVE_FILE = '/settings/beamngFlight/activeplan.json'   -- the active plan, kept like a real unit keeps it
                                                               -- through a power cycle (here: reloads, restarts)
local PLANS_DIR = '/settings/beamngFlight/plans/'   -- the catalog: one JSON file per saved plan, its name inside
                                                      -- (the file system lowercases file names: docs/QUIRKS.md)

local log = function() end
local plan = {}               -- waypoints: { kind = 'airport' | 'user' | 'fix' | 'vor' | 'ndb', ident, name, lat, lon,
                              --   elevFt (airports), altFt (planned altitude there, from an imported plan) }
local cruiseFt = nil          -- the plan's cruise altitude, from an imported plan (nothing uses it yet: #54)
local planVersion = 0         -- bumped on every change (the UI asks for the plan when it changes)
local leg = nil               -- the active leg: { from = { lat, lon, ident }, to = waypoint, toIndex = i or nil,
                              --   direct = true for a direct-to }
local ended = false           -- passed the last waypoint (NAV keeps the last leg's track)
local repeatPlan = false      -- debug (SYS page): past the last waypoint, start the plan over (real units don't)
local out = nil               -- this frame's numbers, for the flight state
local holdFor = FIX_HOLD_S    -- s left before sequencing trusts the position again
local lastLat, lastLon = nil, nil   -- last frame's position (jump test)

local function wp(a)
  return { kind = a.kind or 'airport', ident = a.ident, name = a.name, lat = a.lat, lon = a.lon, elevFt = a.elevFt,
    altFt = a.altFt }
end
local function save()
  local ok, err = pcall(jsonWriteFile, SAVE_FILE, { plan = plan, leg = leg, cruiseFt = cruiseFt })
  if not ok then log('E', 'nav: saving ' .. SAVE_FILE .. ' failed: ' .. tostring(err)) end
end
local function changed() planVersion = planVersion + 1; save() end

function M.init(logFn)
  log = logFn or log
  local ok, t = pcall(jsonReadFile, SAVE_FILE)
  if ok and type(t) == 'table' and type(t.plan) == 'table' then
    plan, cruiseFt = {}, tonumber(t.cruiseFt)
    for _, w in ipairs(t.plan) do if w.lat and w.lon then plan[#plan + 1] = wp(w) end end
    if type(t.leg) == 'table' and t.leg.to and t.leg.from then
      leg = { from = t.leg.from, to = t.leg.toIndex and plan[t.leg.toIndex] or wp(t.leg.to), toIndex = t.leg.toIndex,
        direct = t.leg.direct }
      if leg.toIndex and not plan[leg.toIndex] then leg = nil end
    end
    log('I', string.format('nav: plan of %d waypoint(s) restored%s', #plan, leg and (', active: ' .. tostring(leg.to.ident)) or ''))
  end
end

-- a user waypoint at lat / lon, named USR01, USR02... (the first name not in the plan)
function M.userWaypoint(lat, lon)
  local used = {}
  for _, w in ipairs(plan) do used[w.ident] = true end
  local n = 1
  while used[string.format('USR%02d', n)] do n = n + 1 end
  return { kind = 'user', ident = string.format('USR%02d', n), name = string.format('%.4f, %.4f', lat, lon), lat = lat, lon = lon }
end

-- ---- commands -----------------------------------------------------------------------------------------

-- direct-to a waypoint (an airport record or { ident, lat, lon }) from the present position; if it's in the plan,
-- the plan carries on after it
function M.directTo(a, pos)
  if not (a and a.lat and a.lon) then return 'no waypoint' end
  if not (pos and pos.lat and pos.lon) then return 'no position' end
  local idx
  for i, w in ipairs(plan) do if w.ident == a.ident then idx = i; break end end
  leg = { from = { lat = pos.lat, lon = pos.lon, ident = 'P.POS' }, to = idx and plan[idx] or wp(a), toIndex = idx,
    direct = true }
  ended = false
  changed()
  log('I', 'nav: direct to ' .. tostring(a.ident) .. (idx and ' (in the plan)' or ''))
end

-- cancel a direct-to: back to the plan (the leg ahead of the plane), or no active leg
function M.cancel(pos)
  leg, ended = nil, false
  if #plan >= 2 and pos and pos.lat then M.activateNearest(pos) end
  changed()
end

-- make leg i (from plan[i - 1] to plan[i]) the active one
function M.activateLeg(i)
  if not (plan[i] and plan[i - 1]) then return 'no leg ' .. tostring(i) end
  local f = plan[i - 1]
  leg = { from = { lat = f.lat, lon = f.lon, ident = f.ident }, to = plan[i], toIndex = i }
  ended = false
  changed()
end

-- activate the plan from the leg the plane is on or nearest ahead of it
function M.activateNearest(pos)
  local best, bestD
  for i = 2, #plan do
    local a, b = plan[i - 1], plan[i]
    local xt, at = geo.crossAlong(a.lat, a.lon, b.lat, b.lon, pos.lat, pos.lon)
    local len = geo.distance(a.lat, a.lon, b.lat, b.lon)
    if at < len then   -- (not yet past this leg's end)
      local d = math.abs(xt) + math.max(0, -at)
      if not bestD or d < bestD then best, bestD = i, d end
    end
  end
  return M.activateLeg(best or 2)
end

-- After an edit, find the active waypoint again (by identity: the same table) and rebuild the leg around it, as real
-- units keep the active leg through plan edits. A plan leg starts at the waypoint before it (or where it started, when
-- it's now first); a direct-to keeps its start. fallback: the index to use when the active waypoint was deleted (the
-- one after it becomes active).
local function reresolve(fallback)
  if not (leg and leg.toIndex) then return end
  local at
  for k, w in ipairs(plan) do if w == leg.to then at = k; break end end
  if not at and fallback and plan[fallback] then at = fallback end
  if not at then leg = nil; return end
  leg.to, leg.toIndex = plan[at], at
  if not leg.direct and plan[at - 1] then
    local f = plan[at - 1]
    leg.from = { lat = f.lat, lon = f.lon, ident = f.ident }
  end
end

-- the plan: insert a waypoint at position i (default: the end), remove one, move one, clear, invert
-- Inserting right before the active waypoint splits the active leg: the new waypoint becomes the one flown to, as
-- real units do (the leg kept its old target and only moved its start, so the plane cut across to join the line from
-- the new waypoint, 2026-12-05). A direct-to keeps its target.
function M.insert(a, i)
  i = math.max(1, math.min(tonumber(i) or (#plan + 1), #plan + 1))
  local w = wp(a)
  table.insert(plan, i, w)
  if leg and not leg.direct and leg.toIndex == i then leg.to = w end
  reresolve()
  changed()
end
function M.remove(i)
  if not plan[i] then return 'no waypoint ' .. tostring(i) end
  local wasActive = leg and leg.to == plan[i]
  table.remove(plan, i)
  reresolve(wasActive and i or nil)
  changed()
end
function M.move(i, by)
  local j = i + by
  if not (plan[i] and plan[j]) then return end
  plan[i], plan[j] = plan[j], plan[i]
  reresolve()
  changed()
end
function M.clear() plan, leg, ended, cruiseFt = {}, nil, false, nil; changed() end
function M.invert()   -- (the way back: the active leg ends; activate a leg of the inverted plan)
  local r = {}
  for i = #plan, 1, -1 do r[#r + 1] = plan[i] end
  plan, leg, ended = r, nil, false
  changed()
end

-- ---- the catalog: saved plans, as real units keep stored flight plans next to the active one ----------------

local function planFile(name) return PLANS_DIR .. name:lower():gsub('[^%w%-]+', '_') .. '.json' end
local function planDistance(list)
  local d = 0
  for i = 2, #list do d = d + geo.distance(list[i - 1].lat, list[i - 1].lon, list[i].lat, list[i].lon) end
  return d
end

-- A catalog entry's file: only a plan file directly in PLANS_DIR (the UI sends the file back; nothing outside it)
local function catalogFile(f)
  f = tostring(f or '')
  local name = f:match('^(.*/)([^/]+)$') and f:match('([^/]+)$')
  if not name or name:find('%.%.') or f:lower() ~= (PLANS_DIR .. name):lower() then return nil end
  if not FS:fileExists(f) then return nil end
  return f
end

-- read one catalog file: { name, waypoints, cruiseFt, notes, saved, source = 'LNM' or nil }, or nil and why not
local function readPlanFile(f)
  -- The game lists a file whose name has capital letters but can't open it on Linux (docs/QUIRKS.md, 2026-12-10);
  -- Little Navmap's default names have them. Say so rather than failing quietly.
  if not FS:fileExists(f) then return nil, 'the game can\'t open this file name: rename it in lowercase' end
  local ext = planfiles.formatOf(f)
  if ext then   -- another program's plan (planfiles.lua): its name is the file's name
    local t, err = planfiles.read(f)
    if not t then return nil, err end
    t.name, t.source = f:match('([^/]+)%.[%w]+$'), planfiles.formats[ext].label
    return t
  end
  local ok, t = pcall(jsonReadFile, f)
  if ok and type(t) == 'table' and type(t.name) == 'string' and type(t.waypoints) == 'table' then return t end
  return nil, 'not a plan file'
end

-- the saved plans: { file, name, route = 'KAPA KDEN ...', count, dist (m), saved (os.time), source ('LNM' for
-- Little Navmap's), error (a file we couldn't read, listed so the player sees why it won't load) }
function M.catalog()
  local list = {}
  local files = FS:findFiles(PLANS_DIR, '*.json', 0, false, false) or {}
  for ext in pairs(planfiles.formats) do
    for _, f in ipairs(FS:findFiles(PLANS_DIR, '*.' .. ext, 0, false, false) or {}) do files[#files + 1] = f end
  end
  for _, f in ipairs(files) do
    local t, err = readPlanFile(f)
    if t then
      local idents = {}
      for _, w in ipairs(t.waypoints) do idents[#idents + 1] = tostring(w.ident) end
      list[#list + 1] = { file = f, name = t.name, route = table.concat(idents, ' '), count = #t.waypoints,
        dist = planDistance(t.waypoints), saved = t.saved, source = t.source }
    else
      log('W', 'nav: unreadable plan file ' .. tostring(f) .. ': ' .. tostring(err))
      list[#list + 1] = { file = f, name = f:match('([^/]+)$'), route = 'unreadable: ' .. tostring(err), count = 0,
        dist = 0, error = err }
    end
  end
  table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  return list
end

-- the active plan into the catalog as name (default: first-last ident); a second save under a name overwrites it
function M.savePlan(name)
  if #plan == 0 then return 'the plan is empty' end
  name = tostring(name or ''):gsub('^%s+', ''):gsub('%s+$', '')
  if name == '' then name = plan[1].ident .. (#plan > 1 and ('-' .. plan[#plan].ident) or '') end
  local list = {}
  for i, w in ipairs(plan) do list[i] = wp(w) end
  if not FS:directoryExists(PLANS_DIR) then FS:directoryCreate(PLANS_DIR, true) end
  local ok, err = pcall(jsonWriteFile, planFile(name), { name = name, waypoints = list, cruiseFt = cruiseFt,
    saved = os.time() })
  if not ok then return 'saving failed: ' .. tostring(err) end
  log('I', 'nav: plan saved as ' .. name)
  return 'saved ' .. name
end

-- a saved plan (its catalog file) becomes the active plan (reversed with invert), and the leg nearest ahead of the
-- plane is activated. Returns what was left out of an imported plan (procedures, alternates), for the player.
function M.loadPlan(file, invert, pos)
  local f = catalogFile(file)
  local t, err = f and readPlanFile(f)
  if not t then return 'cannot load ' .. tostring(file) .. (err and (': ' .. err) or '') end
  local list = {}
  for _, w in ipairs(t.waypoints) do if w.lat and w.lon then list[#list + 1] = wp(w) end end
  if invert then for i = 1, math.floor(#list / 2) do list[i], list[#list + 1 - i] = list[#list + 1 - i], list[i] end end
  plan, leg, ended, cruiseFt = list, nil, false, tonumber(t.cruiseFt)
  if #plan >= 2 and pos and pos.lat then M.activateNearest(pos) end
  changed()
  local notes = t.notes and #t.notes > 0 and table.concat(t.notes, '; ') or nil
  log('I', 'nav: loaded plan ' .. tostring(t.name) .. (invert and ' (inverted)' or '') .. (notes and (': ' .. notes) or ''))
  return notes and ('loaded ' .. tostring(t.name) .. ': ' .. notes) or nil
end

function M.deletePlan(file)
  local f = catalogFile(file)
  if not f then return 'no plan ' .. tostring(file) end
  FS:removeFile(f)
  log('I', 'nav: deleted saved plan ' .. tostring(f))
end

-- ---- every frame ----------------------------------------------------------------------------------------

local function nextLegFrom(i)
  if not plan[i + 1] then return nil end
  local f = plan[i]
  return { from = { lat = f.lat, lon = f.lon, ident = f.ident }, to = plan[i + 1], toIndex = i + 1 }
end

-- Repeat plan (debug): after the last waypoint, the leg to the first one; a closed plan (A B C D A) goes on with the
-- leg to its second waypoint, since its last one is already the first.
function M.setRepeat(on) repeatPlan = on == true end
local function wrapLeg()
  if not (repeatPlan and #plan >= 2 and leg.toIndex == #plan) then return nil end
  local first, last = plan[1], plan[#plan]
  if #plan >= 3 and geo.distance(first.lat, first.lon, last.lat, last.lon) < 100 then return nextLegFrom(1) end
  return { from = { lat = last.lat, lon = last.lon, ident = last.ident }, to = first, toIndex = 1 }
end

-- the player's vehicle changed or respawned (core.lua): hold sequencing until its position is trusted
function M.vehicleChanged()
  holdFor, lastLat, lastLon = FIX_HOLD_S, nil, nil
end

-- whether this frame's position can be trusted for sequencing (see FIX_HOLD_S); once per frame
local function fixTrusted(dt, f)
  if not (f.lat and f.lon) then lastLat, lastLon = nil, nil; holdFor = FIX_HOLD_S; return false end
  local jump = lastLat and geo.distance(lastLat, lastLon, f.lat, f.lon) or 0
  lastLat, lastLon = f.lat, f.lon
  if (f.gs or 0) > MAX_GS or jump > MAX_GS * (dt or 0) + JUMP_SLACK then
    if holdFor <= 0 then
      log('W', string.format('nav: position jumped %.0f m (gs %.0f m/s): holding the leg %d s', jump, f.gs or 0, FIX_HOLD_S))
    end
    holdFor = FIX_HOLD_S
    return false
  end
  holdFor = holdFor - (dt or 0)
  return holdFor <= 0
end

-- `hops`: legs already moved on this frame (the update runs again on the new leg, with trusted already decided)
function M.update(dt, flight, hops, trusted)
  out = nil
  local f = flight and flight.fields or {}
  if not hops then hops, trusted = 0, fixTrusted(dt, f) end
  if not leg then return end
  if not (f.lat and f.lon) then out = { to = leg.to.ident, noPos = true }; return end
  local a, b = leg.from, leg.to
  local len = geo.distance(a.lat, a.lon, b.lat, b.lon)
  local xt, at = geo.crossAlong(a.lat, a.lon, b.lat, b.lon, f.lat, f.lon)

  -- sequencing: the next leg once the remaining distance along this one is within the turn's lead distance
  local nxt = leg.toIndex and (nextLegFrom(leg.toIndex) or wrapLeg())
  if not trusted then
    -- (holding: no sequencing, no end of plan)
  elseif nxt then
    local gs = f.gs or 0
    local r = gs * gs / (G * math.tan(math.rad(TURN_BANK)))
    local c1 = geo.bearing(b.lat, b.lon, a.lat, a.lon) + 180   -- (the course arriving at b)
    local c2 = geo.bearing(b.lat, b.lon, nxt.to.lat, nxt.to.lon)
    local turn = math.abs((c2 - c1 + 540) % 360 - 180)
    local lead = turn < 1 and 0 or r * math.tan(math.rad(math.min(turn, 120)) / 2)
    -- At most one hop per waypoint a frame. A teleport (BeamNG.Earth placing the plane) reads as a huge ground speed
    -- for a frame, so a lead longer than every leg: with Repeat plan the hops went round the plan forever in one frame
    -- and hung the game (2026-12-06; the tail call below never overflows the stack).
    if (len - at <= lead or at >= len) and hops < #plan then
      log('I', string.format('nav: next leg %s -> %s (gs %.0f m/s, lead %.0f m, %.0f m of %.0f m along)',
        tostring(nxt.from.ident), tostring(nxt.to.ident), gs, lead, at, len))
      leg = nxt
      changed()
      return M.update(0, flight, hops + 1, trusted)
    end
  elseif at >= len and not ended then
    ended = true
    log('I', 'nav: end of plan (passed ' .. tostring(b.ident) .. ')')
  end

  -- desired track: the course along the leg at the plane's abeam point (past the end: the leg's final course)
  local la, lo = geo.destination(a.lat, a.lon, geo.bearing(a.lat, a.lon, b.lat, b.lon), math.max(0, math.min(at, len - 1)))
  local dtk = geo.bearing(la, lo, b.lat, b.lon)
  local dis = geo.distance(f.lat, f.lon, b.lat, b.lon)

  -- CDI scale: terminal within TERM_RADIUS of the plan's first or last airport, else en route
  local scale, scaleName = CDI_ENR, 'ENR'
  for _, w in ipairs({ plan[1], plan[#plan], not leg.toIndex and leg.to or nil }) do
    if w and w.kind == 'airport' and geo.distance(f.lat, f.lon, w.lat, w.lon) < TERM_RADIUS then
      scale, scaleName = CDI_TERM, 'TERM'
    end
  end

  out = {
    from = a.ident, to = b.ident, toName = b.name, toIndex = leg.toIndex, direct = leg.direct or nil,
    dtk = dtk, xtk = xt, dis = dis, brg = geo.bearing(f.lat, f.lon, b.lat, b.lon),
    ete = (f.gs or 0) > 1 and dis / f.gs or nil,
    cdiScale = scale, cdiName = scaleName, ended = ended or nil, planVersion = planVersion,
  }
end

-- this frame's numbers for the flight state (nil: no active leg)
function M.ui() return out end

-- the target in the old direct-to shape (ident, name, dist, brg, eta), for the PFD and MFD until they read nav
function M.target()
  if not leg then return nil end
  local t = { ident = leg.to.ident, name = leg.to.name, elevFt = leg.to.elevFt }
  if out and not out.noPos then t.dist, t.brg, t.eta = out.dis, out.brg, out.ete end
  return t
end

-- the whole plan for the FPL page and the map (sent when planVersion changes): waypoints with leg DTK / distance
function M.plan()
  local list = {}
  for i, w in ipairs(plan) do
    local e = { kind = w.kind, ident = w.ident, name = w.name, lat = w.lat, lon = w.lon }
    if i > 1 then
      local p = plan[i - 1]
      e.legDtk = geo.bearing(p.lat, p.lon, w.lat, w.lon)
      e.legDis = geo.distance(p.lat, p.lon, w.lat, w.lon)
    end
    list[i] = e
  end
  return { version = planVersion, waypoints = list, activeIndex = leg and leg.toIndex or nil,
    direct = leg and leg.direct and { ident = leg.to.ident, lat = leg.to.lat, lon = leg.to.lon,
      fromLat = leg.from.lat, fromLon = leg.from.lon } or nil }
end

function M.version() return planVersion end
function M.hasLeg() return leg ~= nil end

return M
