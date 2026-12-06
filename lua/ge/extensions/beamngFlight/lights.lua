-- Airport lights (#15): runway edge and threshold / end lights at the lighted airports near the camera, drawn in the
-- 3D world. The shared light layer PAPI, approach lights and the beacon will use (#58-#60). Spec:
-- docs/feature-specs/airports.md "Airport lights"; rules and numbers: docs/references/airport-lighting.md (FAA AC
-- 150/5340-30J for where lights go, JO 7110.65 3-4 for when they're on and how bright, FAA-E-2772B for intensities).
--
-- What a pilot sees, and how it's made:
-- - Each light is a halo: a camera-facing quad with the game's corona texture (art/shapes/beamng_flight/halo_*.dae,
--   made by tools/halo_dae.py). The shape holds 13 sizes of the quad and the engine picks one by the light's size on
--   screen: real size near, then shrinking slowly with distance and never under a few pixels, so a runway still reads
--   as lines from far away. No Lua runs for that.
-- - Brightness: each of those sizes has its own material, set at most once a second (only when a value changed) from
--   the sun's elevation (night ~0.08x, brighter toward sunset, the materials dark by day: lights are on from sunset to
--   sunrise, JO 7110.65 3-4-10) and from Allard's law: a size drawn at distance d gets log(E / Et) relative to near,
--   E = I e^(-3 d / visibility) / d^2 with the light's intensity I for the step set by the visibility (JO 7110.65 TBL
--   3-4-9), Et the night detection threshold. So lights fade out where a real one could no longer be seen (~7 km for a
--   step-1 edge light on a clear night) and carry further in steps 2-5.
-- - Steady lights (the white edge lights) are items in a small Forest per airport: cheap by the thousand. Lights that
--   show a different colour each way (threshold green outward / red inward, the yellow caution zone toward a landing
--   aircraft, red edge lights before a displaced threshold) are TSStatics in sets: per set, the side facing the camera
--   is shown and the other hidden, from one dot product a frame (a Forest can't hide single items, or itself).
-- - Nothing is ever deleted (deleting Forests or many objects crashed the game three times, docs/QUIRKS.md): Forest
--   items are removed a batch a frame and the empty Forest goes back to a pool; TSStatics are hidden and reused.
--   Reloading our code adopts what the last load left (by name) and clears it the same way.
-- - A rebase (BeamNG.Earth moving the world's origin) moves the TSStatics and remakes the Forest items in a fresh
--   Forest from the pool (items can't be moved; adding is ~5 us each), the old one emptied in batches.

local M = {}

local FT = 0.3048
local MI = 1609.344

-- preferences and tuning, in one place (docs/SETTINGS.md)
local CFG = {
  radiusM = 40000,        -- airports with lights within this of the camera (spec)
  dropM = 44000,          -- and dropped beyond this (hysteresis)
  refreshS = 5,           -- how often the set of airports is checked
  materialsS = 1,         -- how often brightness is worked out again (dark: 1 s)
  halo = 1.6,             -- the halo's size near (m): the shape's scale
  lift = 0.6,             -- the halo's centre above the ground (m)
  removePerFrame = 300,   -- Forest items removed a frame at most (QUIRKS: batches are safe)
  buildMsPerFrame = 2,    -- time a frame for making objects
  groundPerS = 150,       -- new ground heights asked a second (x 4 lattice corners; BeamNG.Earth's cap ~2000 for all)
  nightBase = 0.16,       -- brightness at night (green kept its colour up to ~0.16, QUIRKS; dark: 0.08 half as bright)
}

-- the sun's elevation (deg) -> base brightness; lights on below SUN_ON (sunset). First guesses between the measured
-- points (night 0.08 good; sun +5 deg: 1x). LATER: check at -2 / 0 deg in game.
local SUN_ON = 0
local SUN_HYST = 0.3
local SUN_BRIGHT = { { -90, CFG.nightBase }, { -6, CFG.nightBase }, { -3, 0.3 }, { 0, 0.6 } }

-- light colours (the corona material's tint; a warm white came out nearly neutral, so it's warmer than looks right)
local COLOURS = { white = { 1, 0.8, 0.5 }, yellow = { 1, 0.65, 0.05 }, green = { 0, 1, 0.25 }, red = { 1, 0.03, 0 } }

-- light intensity (cd) by step, HIRL edge lights (FAA-E-2772B Table 3-1). LATER: MIRL and threshold / end lights
-- have their own figures (AC 150/5345-46); until read, the same.
local STEP_CD = { 15, 120, 500, 2500, 10000 }
-- the step at night by the visibility (miles), HIRL (JO 7110.65 TBL 3-4-9). LATER: MIRL's own (TBL 3-4-10) needs a
-- material set per class.
local function nightStep(visMi)
  if visMi > 5 then return 1 elseif visMi >= 3 then return 2 elseif visMi >= 1 then return 3 end
  return 4
end
-- lux: the eye's threshold for a point of light at night. Ours, calibrated: 2e-7 (marine lights' standard) cut a
-- step-1 runway off at ~7 km, short of what pilots see (dark, 2026-12-06); 2e-8 gives ~15 km (8 NM), between that
-- and the dark-adapted eye's limit for stars (~1e-8). References "How far lights are seen".
local ET = 2e-8
local D0 = 200            -- m: the distance brightness is relative to
local VIS_DEFAULT = 40000 -- m, when the weather gives none

-- placement (AC 150/5340-30J 2.3.1, 2.3.2)
local EDGE_MAX_M = 200 * FT     -- edge lights at most this far apart
local EDGE_OUT_M = 10 * FT      -- outside the runway edge (2-10 ft; 10 where jets use it)
local THR_BEFORE_M = 10 * FT    -- threshold / end lights before the threshold (2-10 ft)
local THR_STEP_M = 10 * FT      -- threshold lights 10 ft apart
local CAUTION_M = 2000 * FT     -- the yellow caution zone: the last 2000 ft or half the runway
local INSTRUMENT_FT = 5000      -- ours: medium / large airports' runways this long are instrument runways (spec)

-- the halo's size curve: must match tools/halo_dae.py's defaults (the shapes were made with them)
local CURVE = { near = 12, exp = 0.25, min = 5, step = math.sqrt(2), levels = 13 }
local SHAPE_DIR = '/art/shapes/beamng_flight/'
local NAME = 'bnfLights'
local MAX_LIGHTS_PER_AIRPORT = 20000   -- (bounded: no airport has more)
local MAX_ADOPT = 4096

local log = function() end
local status = { state = 'inactive', reason = 'not started' }
local group = nil
local itemData = {}         -- colour -> TSForestItemData
local forestPool = {}       -- empty Forests to reuse
local forestN = 0
local staticPool = {}       -- colour -> hidden TSStatics to reuse
local removals = {}         -- { forest, items, i }: Forest items being removed, a batch a frame
local airports = {}         -- ident -> { ident, dist, lights, sets, forest, items, built, groundAsks }
local unlit = {}            -- ident -> true: no lighted runway with coordinates (skipped)
local refreshIn, materialsIn = 0, 0
local groundBudget = 0
local switchU = {}          -- level k -> the halo's on-screen width (px, at real size) below which level k+1 is drawn
local written = {}          -- material name -> the last brightness written
local lightsOn = false
local A = nil               -- beamngFlight/airports.lua

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'lights: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

local function earth()
  local api = rawget(_G, 'beamngEarth_api')
  if not (api and api.toGame and api.toGeo and api.groundHeight and api.has and api.has('frameChange')) then
    return nil
  end
  return api
end

-- ---- the halo's size curve and its brightness per size ----------------------------------------------------------

-- the width (px) tools/halo_dae.py aims a halo at, by its real width u (px)
local function aimPx(u)
  if u >= CURVE.near then return u end
  return math.max(CURVE.min, CURVE.near * (u / CURVE.near) ^ CURVE.exp)
end

local function initCurve()
  for k = 0, CURVE.levels - 2 do
    local lo, hi = 1e-6, 1e6
    for _ = 1, 200 do   -- (bisection, a fixed number of steps)
      local mid = math.sqrt(lo * hi)
      if CURVE.step ^ (k + 0.5) * mid < aimPx(mid) then lo = mid else hi = mid end
    end
    switchU[k] = hi
  end
end

-- the distance (m) each size level is drawn at, for this field of view and screen height
local function levelDistances()
  local vm = GFXDevice and GFXDevice.getVideoMode and GFXDevice.getVideoMode()
  local fov = core_camera and core_camera.getFovRad and core_camera.getFovRad()
  local h = vm and tonumber(vm.height) or 1080
  fov = tonumber(fov) or math.rad(65)
  local f = h / 2 / math.tan(fov / 2)   -- (BeamNG's FOV is vertical) pixels per metre at 1 m
  local out = {}
  for k = 0, CURVE.levels - 1 do
    local u
    if k == 0 then u = CFG.halo * f / 100
    elseif k == CURVE.levels - 1 then u = switchU[k - 1] / 2
    else u = math.sqrt(switchU[k - 1] * switchU[k]) end
    out[k] = CFG.halo * f / u
  end
  return out
end

local function sunElevation()
  local sky = scenetree.findObject('sunsky')
  local e = sky and tonumber(sky.elevation)
  if e then return e end
  local env = rawget(_G, 'core_environment')
  local ls = env and env.getLightState and env.getLightState()
  if type(ls) == 'table' and ls.isNight ~= nil then return ls.isNight and -10 or 30 end
  return nil
end

local function sunBase(e)
  if e <= SUN_BRIGHT[1][1] then return SUN_BRIGHT[1][2] end
  for i = 2, #SUN_BRIGHT do
    local a, b = SUN_BRIGHT[i - 1], SUN_BRIGHT[i]
    if e <= b[1] then   -- (log-linear between the points)
      local t = (e - a[1]) / (b[1] - a[1])
      return math.exp(math.log(a[2]) + t * (math.log(b[2]) - math.log(a[2])))
    end
  end
  return SUN_BRIGHT[#SUN_BRIGHT][2]
end

local function material(name)
  local m = scenetree.findObject(name)
  if not m then
    m = createObject('Material')
    m:setField('mapTo', 0, name)
    m.canSave = false
    -- the older material kind the game's own coronas use (client/core.lua Corona_Mat): unlit texture, added with
    -- its alpha as the falloff; double-sided, as a billboard can show the camera its back (QUIRKS)
    m:setField('diffuseMap', 0, '/core/art/special/corona.color.dds')
    m:setField('emissive', 0, '1')
    m:setField('translucent', 0, '1')
    m:setField('translucentBlendOp', 0, 'AddAlpha')
    m:setField('translucentZWrite', 0, '0')
    m:setField('castShadows', 0, '0')
    m:setField('doubleSided', 0, '1')
    m:registerObject(name)
  end
  return m
end

local function setBrightness(colour, k, b)
  local name = 'bnfLight_' .. colour .. '_L' .. k
  local last = written[name]
  if last and math.abs(b - last) <= 0.02 * math.max(b, last) + 1e-6 then return end
  local c = COLOURS[colour]
  local m = material(name)
  m:setField('diffuseColor', 0, string.format('%.5f %.5f %.5f 1', c[1] * b, c[2] * b, c[3] * b))
  m:flush()
  m:reload()
  written[name] = b
end

-- every light's brightness, by the sun, the visibility and the distance its size level is drawn at
local function updateMaterials(api)
  local e = sunElevation()
  if e then lightsOn = lightsOn and e < SUN_ON + SUN_HYST or e < SUN_ON - SUN_HYST end
  local w = api and api.weather and api.weather()
  local vis = w and tonumber(w.visibilityM) or VIS_DEFAULT
  vis = math.max(50, vis)
  local I = STEP_CD[nightStep(vis / MI)]
  local function E(d, cd) return cd * math.exp(-3 * d / vis) / (d * d) end
  local ref = math.log10(E(D0, STEP_CD[1]) / ET)
  local base = lightsOn and e and sunBase(e) or 0
  local dist = levelDistances()
  for k = 0, CURVE.levels - 1 do
    local fac = math.max(0, math.min(1.5, math.log10(math.max(E(dist[k], I), 1e-30) / ET) / ref))
    for colour in pairs(COLOURS) do setBrightness(colour, k, base * fac) end
  end
end

-- ---- objects: pools, adopting what a last load left ---------------------------------------------------------------

local function ensureGroup()
  if group and scenetree.findObject(NAME) then return group end
  group = scenetree.findObject(NAME)
  if not group then
    group = createObject('SimGroup')
    group:registerObject(NAME)
    group.canSave = false
    scenetree.MissionGroup:addObject(group.obj or group)
  end
  return group
end

local function getItemData(colour)
  if itemData[colour] then return itemData[colour] end
  local name = 'bnfLight_item_' .. colour
  local d = scenetree.findObject(name)
  if not d then
    d = (worldEditorCppApi and worldEditorCppApi.createObject) and worldEditorCppApi.createObject('TSForestItemData')
      or createObject('TSForestItemData')
    d:setField('shapeFile', 0, SHAPE_DIR .. 'halo_' .. colour .. '.dae')
    d:setField('collidable', 0, '0')
    d:setField('windScale', 0, '0'); d:setField('branchAmp', 0, '0'); d:setField('detailAmp', 0, '0')
    d:registerObject(name)
    if Sim and Sim.getDataBlockSet then Sim.getDataBlockSet():addObject(d) end
  end
  itemData[colour] = d
  return d
end

local function takeForest()
  local f = table.remove(forestPool)
  if f then return f end
  forestN = forestN + 1
  local name = NAME .. '_forest_' .. forestN
  f = scenetree.findObject(name)   -- (a name left by an earlier load would be taken: skip on)
  for _ = 1, MAX_ADOPT do
    if not f then break end
    forestN = forestN + 1
    name = NAME .. '_forest_' .. forestN
    f = scenetree.findObject(name)
  end
  f = createObject('Forest')
  f:registerObject(name)
  ensureGroup():addObject(f.obj or f)
  return f
end

-- a Forest's items removed a batch a frame, then the Forest back to the pool (never deleted: QUIRKS)
local function releaseForest(f, items)
  if f then removals[#removals + 1] = { forest = f, items = items or {}, i = #(items or {}) } end
end

local function takeStatic(colour)
  local pool = staticPool[colour]
  local o = pool and table.remove(pool)
  if o then return o end
  o = createObject('TSStatic')
  o:setField('shapeName', 0, SHAPE_DIR .. 'halo_' .. colour .. '.dae')
  o:setField('collisionType', 0, 'None')
  o:setField('decalType', 0, 'None')
  o.canSave = false
  o:registerObject('')
  ensureGroup():addObject(o.obj)
  return o
end

local function releaseStatic(colour, o)
  o.hidden = true
  staticPool[colour] = staticPool[colour] or {}
  table.insert(staticPool[colour], o)
end

-- what the last load of this code left in the scene (it can't be deleted): TSStatics to the pools, Forests emptied
-- into the pool
local function adopt()
  local g = scenetree.findObject(NAME)
  if not g then return end
  group = g
  local n = math.min(MAX_ADOPT, g:getCount())
  local statics, forests = 0, 0
  for i = 0, n - 1 do
    local o = Sim.upcast(g:getObject(i))
    local cls = o and o:getClassName()
    if cls == 'TSStatic' then
      local colour = tostring(o:getField('shapeName', 0)):match('halo_(%a+)%.dae')
      if colour and COLOURS[colour] then releaseStatic(colour, o); statics = statics + 1 end
    elseif cls == 'Forest' then
      local items = {}
      for _, it in pairs(o:getData():getItems() or {}) do items[#items + 1] = it end
      releaseForest(o, items)
      forests = forests + 1
      local num = tonumber(tostring(o:getName()):match('_forest_(%d+)$'))
      if num and num > forestN then forestN = num end
    end
  end
  if statics + forests > 0 then log('I', string.format('lights: adopted %d halos, %d Forests', statics, forests)) end
end

local function processRemovals()
  local budget = CFG.removePerFrame
  for _ = 1, #removals do
    local r = removals[1]
    if not r then break end
    local fd = r.forest:getData()
    local stop = math.max(0, r.i - budget)
    for k = r.i, stop + 1, -1 do
      fd:removeItem(r.items[k])
      r.items[k] = nil
    end
    budget = budget - (r.i - stop)
    r.i = stop
    if r.i > 0 then break end
    table.remove(removals, 1)
    forestPool[#forestPool + 1] = r.forest
    if budget <= 0 then break end
  end
end

-- ---- layout: where an airport's lights go, by the FAA's rules -----------------------------------------------------

-- An airport's lights in game coordinates (z later, from the ground): { lights = { x, y, colour, set, side }, sets =
-- { x, y, nx, ny } }. A light with a set is a TSStatic shown when the camera is on its side of the set's line
-- ('out': where n points, 'in': the other side); one without is steady (a Forest item).
local function layout(apt, api)
  local lights, sets = {}, {}
  local instrumentAirport = apt.kind == 'medium_airport' or apt.kind == 'large_airport'
  local function add(x, y, colour, set, side)
    if #lights < MAX_LIGHTS_PER_AIRPORT then lights[#lights + 1] = { x = x, y = y, colour = colour, set = set, side = side } end
  end
  local function newSet(x, y, nx, ny)
    sets[#sets + 1] = { x = x, y = y, nx = nx, ny = ny }
    return #sets
  end
  for _, r in ipairs(apt.runways or {}) do
    local e1, e2 = r.ends[1], r.ends[2]
    if r.lighted and e1.lat and e1.lon and e2.lat and e2.lon then
      local x1, y1 = api.toGame(e1.lat, e1.lon, 0)
      local x2, y2 = api.toGame(e2.lat, e2.lon, 0)
      if not (x1 and x2) then return nil end
      local dx, dy = x2 - x1, y2 - y1
      local len = math.sqrt(dx * dx + dy * dy)
      if len > 50 then
        local ux, uy = dx / len, dy / len           -- along, end 1 -> end 2
        local px, py = -uy, ux                      -- across
        local half = (r.widthFt or 75) * FT / 2
        local instrument = instrumentAirport and (r.lengthFt or len / FT) >= INSTRUMENT_FT
        local perSide = instrument and 4 or 3
        local caution = instrument and math.min(CAUTION_M, len / 2) or 0
        -- each end: its pavement end, outward direction, displaced threshold (m)
        local ends = {
          { x = x1, y = y1, ox = -ux, oy = -uy, disp = (e1.displacedFt or 0) * FT },
          { x = x2, y = y2, ox = ux, oy = uy, disp = (e2.displacedFt or 0) * FT },
        }
        for _, e in ipairs(ends) do
          if e.disp >= len / 2 then e.disp = 0 end   -- (bad data)
          e.tx, e.ty = e.x - e.ox * e.disp, e.y - e.oy * e.disp     -- the landing threshold
          if e.disp > 0 then
            -- displaced: green threshold lights outboard at the threshold (innermost in line with the edge lights,
            -- then 10 ft apart outward), seen from the approach; red end lights at the pavement end, seen from the
            -- runway (AC 2.3.2.1.2, 2.3.2.2.2)
            local sg = newSet(e.tx, e.ty, e.ox, e.oy)
            local bx, by = e.tx + e.ox * THR_BEFORE_M, e.ty + e.oy * THR_BEFORE_M
            for _, s in ipairs({ -1, 1 }) do
              for j = 0, perSide - 1 do
                local off = s * (half + EDGE_OUT_M + j * THR_STEP_M)
                add(bx + px * off, by + py * off, 'green', sg, 'out')
              end
            end
            local sr = newSet(e.x, e.y, e.ox, e.oy)
            local ex, ey = e.x + e.ox * THR_BEFORE_M, e.y + e.oy * THR_BEFORE_M
            for _, s in ipairs({ -1, 1 }) do
              for j = 0, perSide - 1 do
                local off = s * (half + EDGE_OUT_M - j * THR_STEP_M)
                add(ex + px * off, ey + py * off, 'red', sr, 'in')
              end
            end
            e.dispSet = sg
          else
            -- one fixture, two colours: green outward (to a landing aircraft), red inward (AC 2.3.2.1.1)
            local st = newSet(e.x, e.y, e.ox, e.oy)
            local bx, by = e.x + e.ox * THR_BEFORE_M, e.y + e.oy * THR_BEFORE_M
            for _, s in ipairs({ -1, 1 }) do
              for j = 0, perSide - 1 do
                local off = s * (half + EDGE_OUT_M - j * THR_STEP_M)
                add(bx + px * off, by + py * off, 'green', st, 'out')
                add(bx + px * off, by + py * off, 'red', st, 'in')
              end
            end
          end
          if caution > 0 then   -- the zone's start, toward this end: yellow seen from behind it (a landing aircraft)
            e.cautionSet = newSet(e.x - e.ox * caution, e.y - e.oy * caution, e.ox, e.oy)
          end
        end
        -- edge lights: two lines along the pavement, evenly spaced, square across (AC 2.3.1.2.1)
        local n = math.max(1, math.ceil(len / EDGE_MAX_M))
        for k = 0, n do
          local s = len * k / n                            -- from end 1
          local ax, ay = x1 + ux * s, y1 + uy * s
          for _, side in ipairs({ -1, 1 }) do
            local x, y = ax + px * side * (half + EDGE_OUT_M), ay + py * side * (half + EDGE_OUT_M)
            local fromEnd = { s, len - s }                 -- to end 1, to end 2
            local done = false
            for i, e in ipairs(ends) do
              if not done and e.disp > 0 and fromEnd[i] < e.disp then
                -- before a displaced threshold: red toward the approach, white the other way (AC 2.3.1.1.3)
                add(x, y, 'red', e.dispSet, 'out'); add(x, y, 'white', e.dispSet, 'in')
                done = true
              end
            end
            for i, e in ipairs(ends) do
              if not done and e.cautionSet and fromEnd[i] <= caution then
                -- the caution zone: yellow toward an aircraft landing toward this end, white the other way
                add(x, y, 'yellow', e.cautionSet, 'in'); add(x, y, 'white', e.cautionSet, 'out')
                done = true
              end
            end
            if not done then add(x, y, 'white') end
          end
        end
      end
    end
  end
  return { lights = lights, sets = sets }
end

-- ---- airports: chosen, grounded, built, dropped ---------------------------------------------------------------

local function hasLights(apt)
  if apt.kind == 'heliport' or apt.kind == 'closed' then return false end
  for _, r in ipairs(apt.runways or {}) do
    if r.lighted and r.ends[1].lat and r.ends[2].lat then return true end
  end
  return false
end

local function dropAirport(a)
  for _, l in ipairs(a.lights or {}) do
    if l.obj then releaseStatic(l.colour, l.obj); l.obj = nil end
  end
  if a.forest then releaseForest(a.forest, a.items); a.forest, a.items = nil, nil end
  airports[a.ident] = nil
end

-- the airports within CFG.radiusM of the camera: new ones planned, far ones dropped
local function refresh(api)
  local cam = core_camera.getPosition()
  local lat, lon = api.toGeo(cam.x, cam.y, cam.z)
  if not lat then return end
  local found = A.within(lat, lon, CFG.dropM, function(i) return not unlit[A.ident(i)] end)
  local seen = {}
  for _, f in ipairs(found) do
    local id = A.ident(f.i)
    seen[id] = f.dist
    if not airports[id] and f.dist <= CFG.radiusM then
      local apt = A.get(f.i)
      if apt and hasLights(apt) then airports[id] = { ident = id, apt = apt, dist = f.dist }
      else unlit[id] = true end
    elseif airports[id] then
      airports[id].dist = f.dist
    end
  end
  for id, a in pairs(airports) do
    if not seen[id] then dropAirport(a) end
  end
end

-- one step of the nearest airport not built yet: lay out, then ground heights, then objects (a time budget a frame)
local function buildStep(api)
  local a = nil
  for _, x in pairs(airports) do
    if not x.built and (not a or x.dist < a.dist) then a = x end
  end
  if not a then return end
  if not a.plan then
    a.plan = layout(a.apt, api)
    if not a.plan then return end          -- (no game coordinates yet)
    a.lights, a.sets, a.next = a.plan.lights, a.plan.sets, 1
    a.waitSince = os.clock()
    if #a.lights == 0 then a.built = true; return end
  end
  -- ground heights, a few a second for everyone (BeamNG.Earth's lattice cap)
  local missing = 0
  for _, l in ipairs(a.lights) do
    if not l.z then
      if groundBudget >= 1 then
        groundBudget = groundBudget - 1
        local z = api.groundHeight(l.x, l.y)
        if z then l.z = z + CFG.lift else missing = missing + 1 end
      else
        missing = missing + 1
      end
    end
  end
  if missing > 0 then
    if not a.slowLogged and os.clock() - a.waitSince > 60 then
      a.slowLogged = true
      log('W', string.format('lights: %s still waits for %d ground heights', a.ident, missing))
    end
    return
  end
  -- objects, within the frame's time budget
  local t0 = os.clock()
  if not a.forest then a.forest, a.items = takeForest(), {} end
  local fd = a.forest:getData()
  local mat, p = MatrixF(true), vec3()
  for i = a.next, #a.lights do
    local l = a.lights[i]
    p:set(l.x, l.y, l.z)
    if l.set then
      local o = takeStatic(l.colour)
      o:setPosition(p)
      o.scale = vec3(CFG.halo, CFG.halo, CFG.halo)
      o.hidden = true                     -- (the set's side shows it, next frame)
      l.obj = o
    else
      mat:setPosition(p)
      a.items[#a.items + 1] = fd:createNewItem(getItemData(l.colour), mat, CFG.halo)
    end
    a.next = i + 1
    if (os.clock() - t0) * 1000 > CFG.buildMsPerFrame then return end
  end
  a.built = true
  for _, s in ipairs(a.sets) do s.outside = nil end
  log('I', string.format('lights: %s built, %d lights (%d steady, %d sets)', a.ident, #a.lights, #a.items, #a.sets))
end

-- each frame: per set, which side of its line the camera is on; its lights switched only when that changes
local function switchSides()
  local cam = core_camera.getPosition()
  for _, a in pairs(airports) do
    if a.built and a.lights then
      local changed = false
      for _, s in ipairs(a.sets) do
        local outside = (cam.x - s.x) * s.nx + (cam.y - s.y) * s.ny > 0
        if outside ~= s.outside then s.outside, changed = outside, true end
      end
      if changed then
        for _, l in ipairs(a.lights) do
          if l.obj then l.obj.hidden = (l.side == 'out') ~= a.sets[l.set].outside end
        end
      end
    end
  end
end

-- ---- interface (beamngFlight_core) ----------------------------------------------------------------------------------

function M.init(logFn, airportsModule)
  log = logFn or log
  A = airportsModule
  initCurve()
  -- the materials before any shape that uses them loads (dark until the first brightness pass)
  for colour in pairs(COLOURS) do
    for k = 0, CURVE.levels - 1 do written['bnfLight_' .. colour .. '_L' .. k] = nil; setBrightness(colour, k, 0) end
  end
  local ok, err = pcall(adopt)
  if not ok then log('E', 'lights: adopting the last load\'s objects: ' .. tostring(err)) end
end

function M.update(dtReal)
  local api = earth()
  if not api then return setStatus('inactive', 'no BeamNG.Earth (API 1.13 or later)') end
  if not (api.ready and api.ready()) or (api.rebasing and api.rebasing()) then
    return setStatus('inactive', 'BeamNG.Earth not ready')
  end
  if not (A and A.ready()) then return setStatus('inactive', 'airports not loaded') end
  if not scenetree.MissionGroup then return setStatus('inactive', 'no level') end
  processRemovals()
  groundBudget = math.min(CFG.groundPerS, groundBudget + CFG.groundPerS * dtReal)
  refreshIn = refreshIn - dtReal
  if refreshIn <= 0 then refreshIn = CFG.refreshS; refresh(api) end
  materialsIn = materialsIn - dtReal
  if materialsIn <= 0 then materialsIn = CFG.materialsS; updateMaterials(api) end
  buildStep(api)
  switchSides()
  setStatus('ok', nil)
end

-- BeamNG.Earth moved the world's origin: every light to the same real place in the new frame (exact,
-- api.fromOldFrame); TSStatics moved, Forest items made again in a fresh Forest (the old one emptied in batches)
-- LATER: with rebases every ~8 km that's ~2400 item changes a minute near a big airport. Counts stayed flat over five
-- rebases (2026-12-06), but BeamNG.Earth saw frames slow after heavy Forest churn (trees.lua); if a long flight shows
-- it, move each Forest with the rebase's transform instead (setPosRot, as trees.lua does) and place later items in
-- its frame.
function M.rebased()
  local api = earth()
  if not api then return end
  for id, a in pairs(airports) do
    if not a.built then
      dropAirport(a)                       -- (planned again at the next refresh, in the new frame)
    else
      for _, l in ipairs(a.lights) do
        local x, y, z = api.fromOldFrame(l.x, l.y, l.z)
        if not x then dropAirport(a); break end
        l.x, l.y, l.z = x, y, z
        if l.obj then l.obj:setPosition(vec3(x, y, z)) end
      end
      if airports[id] then
        for _, s in ipairs(a.sets) do
          s.x, s.y = api.fromOldFrame(s.x, s.y, 0)
          local nx, ny = api.fromOldFrameDir(s.nx, s.ny, 0)
          if nx then s.nx, s.ny = nx, ny end
          s.outside = nil
        end
        local old, oldItems = a.forest, a.items
        a.forest, a.items = takeForest(), {}
        local fd = a.forest:getData()
        local mat, p = MatrixF(true), vec3()
        for _, l in ipairs(a.lights) do
          if not l.set then
            p:set(l.x, l.y, l.z)
            mat:setPosition(p)
            a.items[#a.items + 1] = fd:createNewItem(getItemData(l.colour), mat, CFG.halo)
          end
        end
        releaseForest(old, oldItems)
      end
    end
  end
  refreshIn = 0
end

-- turned off (our code unloading): everything dark and hidden; what can't be removed now (Forest items) the next load
-- adopts and clears
function M.stop()
  for colour in pairs(COLOURS) do
    for k = 0, CURVE.levels - 1 do pcall(setBrightness, colour, k, 0) end
  end
  for _, a in pairs(airports) do
    for _, l in ipairs(a.lights or {}) do if l.obj then pcall(function() l.obj.hidden = true end) end end
  end
end

function M.status()
  local n, lights = 0, 0
  for _, a in pairs(airports) do
    if a.built then n = n + 1; lights = lights + #(a.lights or {}) end
  end
  return { state = status.state, reason = status.reason, airports = n, lights = lights, on = lightsOn }
end

return M
