-- beamngFlightDev_lighttest (development only, never released): a test of drawing airport lights as dots
-- (debugDrawer:drawDot, a fixed pixel size at a world position) before #15 builds the real light layer.
-- Draws one airport's runway edge lights (about every 60 m, 3 m outside the edge) and threshold / end lights (4 each
-- side, 3 m apart, 3 m before the threshold; green seen from outside the runway, red from on it), from our airport
-- data, placed with BeamNG.Earth's toGame and groundHeight. `stress` adds that many dots in a grid round the airport.
-- Logs the Lua time the drawing takes every 2 s. Questions it answers: do dots hide behind terrain and buildings,
-- does fog dim them, what does a frame of ~2000 cost.
--   python3 dev/remote.py lua 'beamngFlightDev_lighttest.start("KBJC", 2000)'   ... .stop()

local M = {}

local FT = 0.3048
local EDGE_MAX_M = 60          -- the FAA's 200 ft at most between edge lights (AC 150/5340-30J 2.3.1.2.1)
local EDGE_OUT_M = 3           -- outside the runway edge (2-10 ft)
local THR_BEFORE_M = 3         -- threshold lights before the threshold (2-10 ft)
local THR_STEP_M = 3           -- 10 ft centres
local LIFT_M = 0.4             -- above the ground
local MAX_LIGHTS = 20000       -- (bounded: no airport needs more)

local lights = nil             -- { { x, y, z, kind = 'edge' | 'thr', ox, oy (outward direction, thr) }, ... }
local pending = nil            -- the airport's runways, waiting for ground heights
local stress = 0
local spent, frames, logIn, frameT = 0, 0, 2, 0
local WHITE, GREEN, RED, AMBER = ColorF(1, 0.95, 0.85, 1), ColorF(0.2, 1, 0.3, 1), ColorF(1, 0.15, 0.1, 1), ColorF(1, 0.75, 0.2, 1)

local function out(level, msg) log(level, 'beamngFlightDev', 'lighttest: ' .. msg) end

-- the lights in game x, y (z later, from the ground); nil and a reason when something is missing
local function layout(code)
  local A, api = rawget(_G, 'beamngFlight_airports'), rawget(_G, 'beamngEarth_api')
  if not (A and A.ready and A.ready()) then return nil, 'airports not loaded' end
  if not (api and api.toGame and api.groundHeight) then return nil, 'no BeamNG.Earth API' end
  local i = A.find(code)
  if not i then return nil, 'no airport ' .. tostring(code) end
  local apt = A.get(i)
  local list = {}
  for _, r in ipairs(apt.runways or {}) do
    local e1, e2 = r.ends[1], r.ends[2]
    if e1.lat and e2.lat and r.widthFt then
      local x1, y1 = api.toGame(e1.lat, e1.lon, 0)
      local x2, y2 = api.toGame(e2.lat, e2.lon, 0)
      if not (x1 and x2) then return nil, 'no game coordinates yet' end
      local dx, dy = x2 - x1, y2 - y1
      local len = math.sqrt(dx * dx + dy * dy)
      local ux, uy = dx / len, dy / len          -- along, from end 1 to end 2
      local px, py = -uy, ux                     -- across
      local half = r.widthFt * FT / 2
      local n = math.ceil(len / EDGE_MAX_M)
      for k = 0, n do
        local ax, ay = x1 + dx * k / n, y1 + dy * k / n
        for _, s in ipairs({ -1, 1 }) do
          list[#list + 1] = { x = ax + px * s * (half + EDGE_OUT_M), y = ay + py * s * (half + EDGE_OUT_M), kind = 'edge', ox = ux, oy = uy }
        end
      end
      for _, e in ipairs({ { x1, y1, -ux, -uy }, { x2, y2, ux, uy } }) do   -- (outward from each end)
        local tx, ty = e[1] + e[3] * THR_BEFORE_M, e[2] + e[4] * THR_BEFORE_M
        for _, s in ipairs({ -1, 1 }) do
          for j = 0, 3 do
            local off = s * (half + EDGE_OUT_M - j * THR_STEP_M)
            list[#list + 1] = { x = tx + px * off, y = ty + py * off, kind = 'thr', ox = e[3], oy = e[4], endKey = string.format('%.1f,%.1f', tx, ty), tx = tx, ty = ty }
          end
        end
      end
    end
  end
  if stress > 0 then
    local ax, ay = api.toGame(apt.lat, apt.lon, 0)
    local side = math.ceil(math.sqrt(stress))
    for k = 0, stress - 1 do
      list[#list + 1] = { x = ax + (k % side - side / 2) * 25, y = ay + (math.floor(k / side) - side / 2) * 25, kind = 'stress' }
    end
  end
  if #list > MAX_LIGHTS then return nil, 'too many lights: ' .. #list end
  return list
end

function M.start(code, nStress)
  stress = math.max(0, math.min(MAX_LIGHTS, tonumber(nStress) or 0))
  local list, err = layout(code or 'KBJC')
  if not list then out('E', err); return err end
  pending, lights = list, nil
  spent, frames, logIn, frameT = 0, 0, 2, 0
  out('I', string.format('%s: %d lights, waiting for ground heights', code or 'KBJC', #list))
  return #list
end

function M.stop() lights, pending = nil, nil; out('I', 'stopped') end

local function draw()
  if pending then   -- ground heights: asked again each frame until every point has one
    local api = rawget(_G, 'beamngEarth_api')
    local missing = 0
    for _, l in ipairs(pending) do
      if not l.z and l.kind ~= 'stress' then
        local z = api and api.groundHeight(l.x, l.y)
        if z then l.z = z + LIFT_M else missing = missing + 1 end
      end
    end
    if missing == 0 then   -- (stress dots: at the first light's height, so BeamNG.Earth isn't asked for thousands)
      for _, l in ipairs(pending) do if l.kind == 'stress' then l.z = pending[1].z + 2 end end
      lights, pending = pending, nil; out('I', #lights .. ' lights placed')
    end
    return
  end
  if not lights then return end
  local t0 = os.clock()
  local cam = core_camera.getPosition()
  local cx, cy = cam.x, cam.y
  local p = vec3()
  for _, l in ipairs(lights) do
    local c, size = WHITE, 5
    if l.kind == 'thr' then
      c = ((cx - l.x) * l.ox + (cy - l.y) * l.oy > 0) and GREEN or RED
      size = 6
    elseif l.kind == 'stress' then
      c = AMBER
    end
    p:set(l.x, l.y, l.z)
    debugDrawer:drawDot(p, size, c)
  end
  spent, frames = spent + (os.clock() - t0), frames + 1
end

function M.onUpdate(dtReal)
  local ok, err = pcall(draw)
  if not ok then out('E', tostring(err)); lights, pending = nil, nil; return end
  logIn = logIn - dtReal
  frameT = frameT + dtReal
  if logIn <= 0 and lights and frames > 0 then
    out('I', string.format('%d dots: %.3f ms Lua per frame, frame %.2f ms (%.0f fps, %d frames)', #lights,
      spent / frames * 1000, frameT / frames * 1000, frames / frameT, frames))
    spent, frames, logIn, frameT = 0, 0, 2, 0
  end
end

-- ---- mesh mode: the same lights as one ProceduralMesh with glowing materials (no per-frame Lua) ----------------
-- Each light an upright quad square to the runway, `size` m: edge lights white, two-sided; threshold / end lights a
-- green quad facing out of the runway and a red one facing in, one-sided (only seen from the front, as a real
-- fixture's lens). Materials: PBR (version 1.5) with an emissive colour and brightness in nits, as BeamNG.Earth's
-- street lamps (lamps.materials.json). ProceduralMesh's front face: winding normal AWAY from the viewer, shading
-- normal toward it (the game's editor/toolUtilities/meshPart.lua face4).
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.mesh("KBJC", 1, 2000)'   ... .meshStop()
local meshObj = nil
local bbWant, noHalo = nil, false   -- (billboard mode, below)
local buildBillboards
local bbEnds = nil   -- runway end -> { x, y, ox, oy (outward), green = { halos }, red = { halos }, outside }

-- each frame: per runway end, which side of the threshold the camera is on (the sign of (camera - threshold) .
-- outward); the halos switch only when it changes: green shown outside, red on the runway side
local function bbSides()
  if not bbEnds then return end
  local cam = core_camera.getPosition()
  for _, e in pairs(bbEnds) do
    local outside = (cam.x - e.x) * e.ox + (cam.y - e.y) * e.oy > 0
    if outside ~= e.outside then
      e.outside = outside
      for _, o in ipairs(e.green) do o.hidden = not outside end
      for _, o in ipairs(e.red) do o.hidden = outside end
    end
  end
end
local HALO = '/core/art/special/corona.color.dds'
local MATS = {   -- name = { colour, two-sided }
  bnfTest_white = { '1 0.85 0.6', true }, bnfTest_green = { '0 1 0.25', false }, bnfTest_red = { '1 0.02 0', false },
  -- halos: a soft glow round each light (the game's own corona texture), its colour kept where bloom would wash it out
  bnfTest_haloLWhite = { '1 0.85 0.6', true, HALO }, bnfTest_haloLGreen = { '0 1 0.25', false, HALO },
  bnfTest_haloLRed = { '1 0.02 0', false, HALO },
}
local HALO_SIZE = 4            -- the halo's size, times the light's

-- a halo: the older material kind the game's own coronas use (client/core.lua Corona_Mat): unlit (emissive) diffuse
-- texture, added with its alpha. (A PBR material's baseColorMap / emissiveMap left the halo a flat square.)
local function haloMaterial(name)
  local def = MATS[name]
  local m = scenetree.findObject(name)
  if not m then
    m = createObject('Material')
    m:setField('mapTo', 0, name)
    m.canSave = false
    m:registerObject(name)
  end
  m:setField('diffuseMap', 0, def[3])
  m:setField('diffuseColor', 0, def[1] .. ' 1')
  m:setField('emissive', 0, '1')
  m:setField('translucent', 0, '1')
  m:setField('translucentBlendOp', 0, 'AddAlpha')
  m:setField('translucentZWrite', 0, '0')
  m:setField('castShadows', 0, '0')
  m:setField('doubleSided', 0, def[2] and '1' or '0')
  m:flush()
  m:reload()
end

local function material(name, nits)
  if MATS[name][3] then return haloMaterial(name) end
  local m = scenetree.findObject(name)
  if not m then
    m = createObject('Material')
    m:setField('mapTo', 0, name)
    m:setField('version', 0, '1.5')
    m.canSave = false
    m:registerObject(name)
  end
  local def = MATS[name]
  m:setField('baseColorFactor', 0, def[1] .. ' 1')
  m:setField('emissiveFactor', 0, def[1])
  if def[3] then m:setField('baseColorMap', 0, def[3]); m:setField('emissiveMap', 0, def[3]) end
  m:setField('emissiveIntensityNits', 0, tostring(nits))
  m:setField('roughnessFactor', 0, '1')
  m:setField('metallicFactor', 0, '0')
  m:setField('castShadows', 0, '0')
  m:setField('doubleSided', 0, def[2] and '1' or '0')
  -- translucent, added onto what's behind: a glow, and no shadow (the opaque quads cast one; ProceduralMesh has no
  -- shadow switch and the material's castShadows was ignored)
  m:setField('translucent', 0, '1')
  m:setField('translucentBlendOp', 0, def[3] and 'AddAlpha' or 'Add')   -- (halos: the texture's alpha is its falloff)
  m:setField('translucentZWrite', 0, '0')
  m:flush()
  m:reload()
end

-- one quad centred at c (relative to the mesh origin), upright, square to the direction (dx, dy), front toward
-- (dx, dy), half-size h
local function quad(part, cx, cy, cz, dx, dy, h)
  local px, py = -dy, dx
  local base = #part.verts
  local P = {
    { cx - px * h, cy - py * h, cz - h }, { cx + px * h, cy + py * h, cz - h },
    { cx + px * h, cy + py * h, cz + h }, { cx - px * h, cy - py * h, cz + h },
  }
  -- winding normal of 1-2-4: (p2 - p1) x (p4 - p1); flip so it points away from the front (dx, dy)
  local ux, uy = P[2][1] - P[1][1], P[2][2] - P[1][2]
  local nx, ny = uy * (2 * h), -ux * (2 * h)   -- (v = (0, 0, 2h))
  local order = { 1, 2, 3, 4 }
  if nx * dx + ny * dy > 0 then order = { 1, 4, 3, 2 } end
  for _, k in ipairs(order) do part.verts[#part.verts + 1] = { x = P[k][1], y = P[k][2], z = P[k][3] } end
  part.normals[#part.normals + 1] = { x = dx, y = dy, z = 0 }
  local n = #part.normals - 1
  for _, f in ipairs({ { 0, 0 }, { 1, 1 }, { 2, 2 }, { 0, 0 }, { 2, 2 }, { 3, 3 } }) do
    part.faces[#part.faces + 1] = { v = base + f[1], n = n, u = f[2] }
  end
end

function M.meshStop()
  if meshObj then pcall(function() meshObj:delete() end); meshObj = nil; out('I', 'mesh: removed') end
end

-- builds once the ground heights are in (they come from the dot layout's pending list)
local meshWant = nil
function M.mesh(code, size, nits)
  M.meshStop()
  noHalo = false
  local list, err = layout(code or 'KBJC')
  if not list then out('E', err); return err end
  pending, lights, stress = list, nil, 0
  meshWant = { size = tonumber(size) or 1, nits = tonumber(nits) or 2000 }
  return #list
end

local function buildMesh()
  local want, src = meshWant, lights
  meshWant, lights = nil, nil   -- (the dots stop: the mesh replaces them)
  for name in pairs(MATS) do material(name, want.nits) end
  local ox, oy, oz = src[1].x, src[1].y, src[1].z
  local parts = {}
  local function part(mat)
    if not parts[mat] then
      parts[mat] = { verts = {}, normals = {}, faces = {}, material = mat,
        uvs = { { u = 0, v = 1 }, { u = 1, v = 1 }, { u = 1, v = 0 }, { u = 0, v = 0 } } }
    end
    return parts[mat]
  end
  local h = want.size / 2
  for _, l in ipairs(src) do
    local cx, cy, cz = l.x - ox, l.y - oy, l.z - oz + h
    if l.kind == 'thr' then
      quad(part('bnfTest_green'), cx, cy, cz, l.ox, l.oy, h)
      quad(part('bnfTest_red'), cx, cy, cz, -l.ox, -l.oy, h)
      if not noHalo then
        quad(part('bnfTest_haloLGreen'), cx, cy, cz, l.ox, l.oy, h * HALO_SIZE)
        quad(part('bnfTest_haloLRed'), cx, cy, cz, -l.ox, -l.oy, h * HALO_SIZE)
      end
    elseif l.kind == 'edge' then
      quad(part('bnfTest_white'), cx, cy, cz, l.ox, l.oy, h)
      if not noHalo then quad(part('bnfTest_haloLWhite'), cx, cy, cz, l.ox, l.oy, h * HALO_SIZE) end
    end
  end
  local list = {}
  for _, p in pairs(parts) do list[#list + 1] = p end
  local m = createObject('ProceduralMesh')
  m:registerObject('bnfTest_lights')
  m.canSave = false
  m:setField('collisionType', 0, 'None')
  scenetree.MissionGroup:addObject(m.obj)
  m:createMesh({ list })
  m:setPosition(vec3(ox, oy, oz))
  meshObj = m
  out('I', string.format('mesh: %d lights as one mesh, %.1f m quads, %d nits', #src, want.size, want.nits))
  if bbWant then buildBillboards(src) end
end

local drawDots = draw
draw = function()
  drawDots()
  if meshWant and lights then buildMesh() end
  bbSides()
end

-- ---- billboard halos: a camera-facing quad from a shape file (art/shapes/bnf_test/halo_*.dae, node BB::halo:
-- Torque's billboard prefix), one TSStatic per light, instead of the mesh's flat halos ----------------------------
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.billboard("KBJC", 0.4, 150, 1.6)'   ... .bbStop()
local bbGroup = nil

function M.bbStop()
  bbEnds = nil
  if bbGroup then pcall(function() bbGroup:deleteAllObjects() bbGroup:delete() end); bbGroup = nil end
end

function M.billboard(code, size, nits, haloSize)
  M.bbStop()
  local n = M.mesh(code, size, nits)
  noHalo = true
  bbWant = { size = tonumber(haloSize) or 1.6 }
  return n
end

buildBillboards = function(src)
  local want = bbWant
  bbWant = nil
  for _, name in ipairs({ 'bnfTest_haloLWhite', 'bnfTest_haloLGreen', 'bnfTest_haloLRed' }) do
    material(name)
    -- (a billboard turns its back to the camera: one-sided, the green and red halos were culled)
    local m = scenetree.findObject(name)
    m:setField('doubleSided', 0, '1'); m:flush(); m:reload()
  end
  bbGroup = createObject('SimGroup')
  bbGroup:registerObject('bnfTest_bb')
  bbGroup.canSave = false
  scenetree.MissionGroup:addObject(bbGroup.obj)
  local function halo(l, colour)
    local o = createObject('TSStatic')
    o:setField('shapeName', 0, '/art/shapes/bnf_test/halo_' .. colour .. '.dae')
    o:setField('collisionType', 0, 'None')
    o:setField('decalType', 0, 'None')
    o.canSave = false
    o:setPosition(vec3(l.x, l.y, l.z + 0.2))
    o.scale = vec3(want.size, want.size, want.size)
    o:registerObject('')
    bbGroup:addObject(o.obj)
    return o
  end
  bbEnds = {}
  for _, l in ipairs(src) do
    if l.kind == 'thr' then
      -- a billboard faces the camera whatever the side: green and red halo each, the side away hidden (bbSides)
      local e = bbEnds[l.endKey]
      if not e then
        e = { x = l.tx, y = l.ty, ox = l.ox, oy = l.oy, green = {}, red = {}, outside = nil }
        bbEnds[l.endKey] = e
      end
      e.green[#e.green + 1] = halo(l, 'Green')
      e.red[#e.red + 1] = halo(l, 'Red')
    elseif l.kind == 'edge' then
      halo(l, 'White')
    end
  end
  local n = 0
  for _ in pairs(bbEnds) do n = n + 1 end
  out('I', string.format('billboards: %d objects, %d runway ends, %.1f m', bbGroup:getCount(), n, want.size))
end

-- ---- benchmark: N billboard halos in a grid at the airport, frame time logged every 3 s ---------------------------
--   kind 'static': N TSStatics; 'switch': the same, plus the per-frame side check (groups of 8, as threshold sets);
--   'forest': N instances of one Forest item type (BeamNG.Earth's trees.lua recipe: a Forest object, a
--   TSForestItemData with the shape, forestData:createNewItem(type, matrix, scale)).
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.bench("KBJC", "forest", 2000)'   ... .benchStop()
local bench = nil
local BENCH_STEP_M = 15

function M.benchStop()
  if not bench then return end
  local b = bench
  bench = nil
  if b.group then pcall(function() b.group:deleteAllObjects() b.group:delete() end) end
  if b.forest then pcall(function() b.forest:delete() end) end
  out('I', 'bench: stopped')
end

function M.bench(code, kind, n)
  M.benchStop()
  -- (at most 5000: deleting 10000 at once crashed the game, 2026-12-06, crash-reports/; see QUIRKS)
  n = math.max(1, math.min(5000, tonumber(n) or 1000))
  local A, api = rawget(_G, 'beamngFlight_airports'), rawget(_G, 'beamngEarth_api')
  local apt = A.get(A.find(code or 'KBJC'))
  local x0, y0 = api.toGame(apt.lat, apt.lon, 0)
  local veh = getPlayerVehicle(0)
  local z0 = api.groundHeight(x0, y0) or (veh and veh:getPosition().z)   -- (the plane, parked at the airport)
  if not z0 then return 'no ground height at the airport yet' end
  material('bnfTest_haloLWhite')
  local m = scenetree.findObject('bnfTest_haloLWhite')
  m:setField('doubleSided', 0, '1'); m:flush(); m:reload()
  -- a squat block (dark: stays in frame from one camera spot): 20 x 20 a layer, 4 m apart; 10000 = 25 layers, 100 m
  local function pos(k)
    local layer, i = math.floor(k / 400), k % 400
    return x0 + (i % 20 - 10) * 4, y0 + (math.floor(i / 20) - 10) * 4, z0 + 2 + layer * 4
  end
  local t0 = os.clock()
  bench = { kind = kind, n = n, t = 0, f = 0, lua = 0, logIn = 3, render = 0, luaAll = 0, idle = 0, wait = 0 }
  if kind == 'forest' then
    local d = scenetree.findObject('bnfTest_haloItem')
    if not d then
      d = (worldEditorCppApi and worldEditorCppApi.createObject) and worldEditorCppApi.createObject('TSForestItemData')
        or createObject('TSForestItemData')
      d:setField('shapeFile', 0, '/art/shapes/bnf_test/halo_White.dae')
      d:setField('collidable', 0, '0')
      d:setField('windScale', 0, '0'); d:setField('branchAmp', 0, '0'); d:setField('detailAmp', 0, '0')
      d:registerObject('bnfTest_haloItem')
      if Sim and Sim.getDataBlockSet then Sim.getDataBlockSet():addObject(d) end
    end
    local f = createObject('Forest')
    f:registerObject('bnfTest_forest')
    scenetree.MissionGroup:addObject(f)
    bench.forest = f
    local fd = f:getData()
    local mat, p = MatrixF(true), vec3()
    for k = 0, n - 1 do
      p:set(pos(k))
      mat:setPosition(p)
      fd:createNewItem(d, mat, 1.6)
    end
  else
    local g = createObject('SimGroup')
    g:registerObject('bnfTest_bench')
    g.canSave = false
    scenetree.MissionGroup:addObject(g.obj)
    bench.group = g
    bench.sets = {}
    for k = 0, n - 1 do
      local o = createObject('TSStatic')
      o:setField('shapeName', 0, '/art/shapes/bnf_test/halo_White.dae')
      o:setField('collisionType', 0, 'None')
      o:setField('decalType', 0, 'None')
      o.canSave = false
      o:setPosition(vec3(pos(k)))
      o.scale = vec3(1.6, 1.6, 1.6)
      o:registerObject('')
      g:addObject(o.obj)
      if kind == 'switch' then
        local s = math.floor(k / 8) + 1
        bench.sets[s] = bench.sets[s] or { x = o:getPosition().x, y = o:getPosition().y, ox = 1, oy = 0, objs = {} }
        table.insert(bench.sets[s].objs, o)
      end
    end
  end
  out('I', string.format('bench %s: %d halos made in %.0f ms', kind, n, (os.clock() - t0) * 1000))
  return n
end

-- the last 3 s window's line (the log can run behind)
function M.benchLast() return bench and bench.last end

local function benchUpdate(dtReal)
  if not bench then return end
  local t0 = os.clock()
  if bench.kind == 'switch' then
    local cam = core_camera.getPosition()
    for _, s in ipairs(bench.sets) do
      local outside = (cam.x - s.x) * s.ox + (cam.y - s.y) * s.oy > 0
      if outside ~= s.outside then
        s.outside = outside
        for _, o in ipairs(s.objs) do o.hidden = false end   -- (all stay shown: the check's cost is what's measured)
      end
    end
  end
  bench.lua, bench.t, bench.f = bench.lua + (os.clock() - t0), bench.t + dtReal, bench.f + 1
  -- the engine's own CPU phases of the last frame (BeamNG.Earth's frameprofile.lua reads the same): Render is where
  -- more objects cost; FPSLimiter is the time left idle under the frame cap (headroom); waitForGPU: GPU-bound
  local m = bench.m or {}   -- (the engine fills the table it is given; it returns nothing)
  bench.m = m
  Engine.Debug.getLastPerformanceMetrics(m)
  bench.render = bench.render + (tonumber(m.Render) or 0)
  bench.luaAll = bench.luaAll + (tonumber(m.Lua) or 0)
  bench.idle = bench.idle + (tonumber(m.FPSLimiter) or 0)
  bench.wait = bench.wait + (tonumber(VariableRegistry.get('$fps::waitForGPU', -1)) or 0)
  bench.logIn = bench.logIn - dtReal
  if bench.logIn <= 0 then
    local f = bench.f
    bench.last = string.format('bench %s %d: frame %.2f ms, render %.2f, idle %.2f, gpuWait %.2f, all Lua %.2f, ours %.3f',
      bench.kind, bench.n, bench.t / f * 1000, bench.render / f, bench.idle / f, bench.wait / f, bench.luaAll / f,
      bench.lua / f * 1000)
    out('I', bench.last)
    bench.t, bench.f, bench.lua, bench.logIn, bench.render, bench.luaAll, bench.idle, bench.wait = 0, 0, 0, 3, 0, 0, 0, 0
  end
end

-- ---- ramp: halos added in steps, spreading outward from the plane on a grid (like many airports' lights round
-- it), each step measured; stops adding and removes everything when a frame passes RAMP_MAX_FRAME_S or a window's
-- average passes RAMP_MAX_AVG_MS. LATER: its stop deletes everything at once, which crashed the game (QUIRKS) ---
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.ramp("forest", 2000, 100000, 20)'
--   ... .rampResults() (one line per step)
local RAMP_MAX_FRAME_S = 0.5
local RAMP_MAX_AVG_MS = 40
local RAMP_EVERY_S = 1
local CUBE_N = 47              -- a 47 x 47 x 47 cube (dark: the cube root of 100000), `spacing` m apart
local TEAR_PER_FRAME = 300     -- removed per frame when stopping: deleting thousands at once crashed the game twice
local tear = nil               -- { items, forest | group, kind, i }: the teardown in progress
local ramp = nil

local function spiral(k)   -- the k-th point of a square spiral round 0, 0 (0-based), in grid steps
  if k == 0 then return 0, 0 end
  local r = math.floor((math.sqrt(k) + 1) / 2)
  local side = 2 * r
  local start = (2 * r - 1) ^ 2
  local o = k - start
  if o < side then return r, -r + 1 + o end
  o = o - side
  if o < side then return r - 1 - o, r end
  o = o - side
  if o < side then return -r, r - 1 - o end
  o = o - side
  return -r + 1 + o, -r
end

function M.rampStop(reason)
  if not ramp then return end
  out('I', 'ramp: stopped (' .. tostring(reason) .. ') at ' .. ramp.n)
  ramp.results[#ramp.results + 1] = 'stopped: ' .. tostring(reason) .. ' at ' .. ramp.n
  M.lastRamp = ramp.results
  tear = { items = ramp.items, kind = ramp.kind, forest = bench and bench.forest, group = bench and bench.group,
    i = #ramp.items, t0 = os.clock() }
  ramp = nil
  bench = nil   -- (its objects are the teardown's now)
end

function M.ramp(kind, step, max, spacing)
  if tear then return 'still tearing down the last ramp (' .. tear.i .. ' left): wait' end
  if ramp then return 'a ramp is running: rampStop() first' end
  M.benchStop()
  local veh = getPlayerVehicle(0)
  if not veh then return 'no vehicle' end
  local p = veh:getPosition()
  material('bnfTest_haloLWhite')
  local m = scenetree.findObject('bnfTest_haloLWhite')
  m:setField('doubleSided', 0, '1'); m:flush(); m:reload()
  bench = { kind = kind, n = 0, t = 0, f = 0, lua = 0, logIn = 1e9, render = 0, luaAll = 0, idle = 0, wait = 0 }
  if kind == 'forest' then
    local d = scenetree.findObject('bnfTest_haloItem')
    if not d then
      d = (worldEditorCppApi and worldEditorCppApi.createObject) and worldEditorCppApi.createObject('TSForestItemData')
        or createObject('TSForestItemData')
      d:setField('shapeFile', 0, '/art/shapes/bnf_test/halo_White.dae')
      d:setField('collidable', 0, '0')
      d:setField('windScale', 0, '0'); d:setField('branchAmp', 0, '0'); d:setField('detailAmp', 0, '0')
      d:registerObject('bnfTest_haloItem')
      if Sim and Sim.getDataBlockSet then Sim.getDataBlockSet():addObject(d) end
    end
    local f = createObject('Forest')
    f:registerObject('bnfTest_forest')
    scenetree.MissionGroup:addObject(f)
    bench.forest, bench.itemData = f, d
  else
    local g = createObject('SimGroup')
    g:registerObject('bnfTest_bench')
    g.canSave = false
    scenetree.MissionGroup:addObject(g.obj)
    bench.group = g
  end
  ramp = { kind = kind, step = tonumber(step) or 2000, max = math.min(100000, tonumber(max) or 100000),
    spacing = tonumber(spacing) or 20, x0 = p.x, y0 = p.y, z0 = p.z + 2, n = 0, wait = 0, results = {},
    frames = 0, t = 0, render = 0, idle = 0, worst = 0, m = {}, items = {} }
  return 'ramping'
end

local function rampAdd()
  local r = ramp
  local mat, pos = MatrixF(true), vec3()
  local t0 = os.clock()
  local upto = math.min(r.max, r.n + r.step)
  for k = r.n, upto - 1 do
    local i, j, l = k % CUBE_N, math.floor(k / CUBE_N) % CUBE_N, math.floor(k / (CUBE_N * CUBE_N))
    pos:set(r.x0 + (i - CUBE_N / 2) * r.spacing, r.y0 + (j - CUBE_N / 2) * r.spacing, r.z0 + l * r.spacing)
    if r.kind == 'forest' then
      mat:setPosition(pos)
      r.items[#r.items + 1] = bench.forest:getData():createNewItem(bench.itemData, mat, 1.6)
    else
      local o = createObject('TSStatic')
      o:setField('shapeName', 0, '/art/shapes/bnf_test/halo_White.dae')
      o:setField('collisionType', 0, 'None')
      o:setField('decalType', 0, 'None')
      o.canSave = false
      o:setPosition(pos)
      o.scale = vec3(1.6, 1.6, 1.6)
      o:registerObject('')
      bench.group:addObject(o.obj)
      r.items[#r.items + 1] = o
    end
  end
  r.n, bench.n = upto, upto
  return (os.clock() - t0) * 1000
end

local function rampUpdate(dtReal)
  local r = ramp
  if not r then return end
  if dtReal > RAMP_MAX_FRAME_S and r.n > 0 then return M.rampStop(string.format('a %.0f ms frame', dtReal * 1000)) end
  Engine.Debug.getLastPerformanceMetrics(r.m)
  r.frames, r.t = r.frames + 1, r.t + dtReal
  r.render, r.idle = r.render + (tonumber(r.m.Render) or 0), r.idle + (tonumber(r.m.FPSLimiter) or 0)
  r.wait = r.wait - dtReal
  if r.wait > 0 then return end
  if r.frames > 0 and r.n > 0 then
    local avg = r.t / r.frames * 1000
    r.results[#r.results + 1] = string.format('%6d: frame %.2f ms, render %.2f, idle %.2f (add %.0f ms)', r.n, avg,
      r.render / r.frames, r.idle / r.frames, r.addMs or 0)
    out('I', 'ramp ' .. r.kind .. ' ' .. r.results[#r.results])
    if avg > RAMP_MAX_AVG_MS then return M.rampStop(string.format('average frame %.1f ms', avg)) end
  end
  if r.n >= r.max then return M.rampStop('reached ' .. r.max) end
  r.addMs = rampAdd()
  r.frames, r.t, r.render, r.idle, r.wait = 0, 0, 0, 0, RAMP_EVERY_S
end

-- each frame while tearing down: the last TEAR_PER_FRAME items removed; then the empty Forest / group deleted
local function tearUpdate()
  local t = tear
  if not t then return end
  local stop = math.max(0, t.i - TEAR_PER_FRAME)
  for k = t.i, stop + 1, -1 do
    local it = t.items[k]
    t.items[k] = nil
    if t.kind == 'forest' then t.forest:getData():removeItem(it) else it:delete() end
  end
  t.i = stop
  if t.i == 0 then
    if t.forest then t.forest:delete() end
    if t.group then t.group:delete() end
    out('I', string.format('ramp: torn down in %.1f s', os.clock() - t.t0))
    tear = nil
  end
end

-- the cube's 8 corners as red dots round the plane, for framing the camera before a ramp (dark); gone once it starts
local marks = nil
function M.cubeMarks(spacing)
  local veh = getPlayerVehicle(0)
  if not veh then return 'no vehicle' end
  local p, sp = veh:getPosition(), tonumber(spacing) or 2
  marks = {}
  for _, i in ipairs({ 0, CUBE_N - 1 }) do
    for _, j in ipairs({ 0, CUBE_N - 1 }) do
      for _, l in ipairs({ 0, CUBE_N - 1 }) do
        marks[#marks + 1] = vec3(p.x + (i - CUBE_N / 2) * sp, p.y + (j - CUBE_N / 2) * sp, p.z + 2 + l * sp)
      end
    end
  end
  return #marks
end
local MARK = ColorF(1, 0.1, 0.1, 1)
local function marksUpdate()
  if ramp then marks = nil end
  if not marks then return end
  for _, m in ipairs(marks) do debugDrawer:drawDot(m, 14, MARK) end
end

function M.tearing() return tear and tear.i or 0 end

-- ---- probe: does a Forest honour `hidden`? (#15: directional light sets as small Forests, switched whole) --------
-- 10 halos (scale 6) in a row 40 m in front of the camera in one Forest, its `hidden` flipped every second for `secs` s; the
-- Forest is kept (never deleted: QUIRKS) and reused by the next probe.
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.hideProbe(10)'
local probe = nil
function M.hideProbe(secs)
  material('bnfTest_haloLWhite')
  local m = scenetree.findObject('bnfTest_haloLWhite')
  m:setField('doubleSided', 0, '1'); m:flush(); m:reload()
  local d = scenetree.findObject('bnfTest_haloItem')
  if not d then
    d = (worldEditorCppApi and worldEditorCppApi.createObject) and worldEditorCppApi.createObject('TSForestItemData')
      or createObject('TSForestItemData')
    d:setField('shapeFile', 0, '/art/shapes/bnf_test/halo_White.dae')
    d:setField('collidable', 0, '0')
    d:setField('windScale', 0, '0'); d:setField('branchAmp', 0, '0'); d:setField('detailAmp', 0, '0')
    d:registerObject('bnfTest_haloItem')
    if Sim and Sim.getDataBlockSet then Sim.getDataBlockSet():addObject(d) end
  end
  local f = scenetree.findObject('bnfTest_probeForest')
  if not f then
    f = createObject('Forest')
    f:registerObject('bnfTest_probeForest')
    scenetree.MissionGroup:addObject(f)
  end
  local fd = f:getData()
  if probe and probe.items then for _, it in ipairs(probe.items) do fd:removeItem(it) end end
  local cam, dir = core_camera.getPosition(), core_camera.getForward()
  local side = vec3(-dir.y, dir.x, 0):normalized()
  local mat, p, items, marks = MatrixF(true), vec3(), {}, {}
  for k = -5, 4 do
    p:set(cam.x + dir.x * 40 + side.x * k * 3, cam.y + dir.y * 40 + side.y * k * 3, cam.z + dir.z * 40)
    mat:setPosition(p)
    items[#items + 1] = fd:createNewItem(d, mat, 6)
    marks[#marks + 1] = vec3(p.x, p.y, p.z - 3)   -- (steady red dots under the halos, to find them)
  end
  f.hidden = false
  probe = { forest = f, items = items, marks = marks, left = tonumber(secs) or 10, tick = 1, flips = 0, flipUs = 0 }
  out('I', 'hideProbe: 10 halos 40 m ahead, red dots under them, blinking every 1 s')
  return 'probe running'
end
local function probeUpdate(dtReal)
  local pr = probe
  if not pr or pr.left <= 0 then return end
  for _, m in ipairs(pr.marks) do debugDrawer:drawDot(m, 8, MARK) end
  pr.left, pr.tick = pr.left - dtReal, pr.tick - dtReal
  if pr.tick > 0 and pr.left > 0 then return end
  pr.tick = 1
  local t0 = os.clock()
  pr.forest.hidden = pr.left > 0 and not pr.forest.hidden or false   -- (shown again at the end)
  pr.flipUs, pr.flips = pr.flipUs + (os.clock() - t0) * 1e6, pr.flips + 1
  out('I', string.format('hideProbe: hidden = %s (isHidden %s)', tostring(pr.forest.hidden),
    tostring(pr.forest:isHidden())))
  if pr.left <= 0 then out('I', string.format('hideProbe: done, %d flips, %.1f us each', pr.flips, pr.flipUs / pr.flips)) end
end
-- ---- detail-level test: halos that grow with distance (tools/halo_dae.py) next to plain ones -----------------------
-- Two lines of TSStatics along the camera's heading on the ground, at 50 m x 2^k (to ~25 km): left the one-level
-- halo_White, right halo_lod_White. The objects are kept and moved by the next call (never deleted: QUIRKS).
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.lodTest(1.6)'
local lodObjs = {}
function M.lodTest(size)
  size = tonumber(size) or 1.6
  material('bnfTest_haloLWhite')
  local m = scenetree.findObject('bnfTest_haloLWhite')
  m:setField('doubleSided', 0, '1'); m:flush(); m:reload()
  local api = rawget(_G, 'beamngEarth_api')
  local cam, f = core_camera.getPosition(), core_camera.getForward()
  local h = math.sqrt(f.x * f.x + f.y * f.y)
  local fx, fy = f.x / h, f.y / h
  local n, k = 0, 0
  for step = 0, 9 do
    local d = 50 * 2 ^ step
    local side = 8 + d * 0.01
    for _, s in ipairs({ { 1, "halo_White" }, { -1, "halo_lod_White" } }) do   -- (s = -1: right of the heading)
      k = k + 1
      local x, y = cam.x + fx * d - fy * side * s[1], cam.y + fy * d + fx * side * s[1]
      local z = api and api.groundHeight and api.groundHeight(x, y)
      z = (z or (cam.z - 30)) + 1.5
      local o = lodObjs[k]
      if not o then
        o = createObject('TSStatic')
        o:setField('shapeName', 0, '/art/shapes/bnf_test/' .. s[2] .. '.dae')
        o:setField('collisionType', 0, 'None')
        o:setField('decalType', 0, 'None')
        o.canSave = false
        o:setPosition(vec3(x, y, z))
        o.scale = vec3(size, size, size)
        o:registerObject('')
        scenetree.MissionGroup:addObject(o.obj)
        lodObjs[k] = o
      else
        o:setPosition(vec3(x, y, z))
        o.scale = vec3(size, size, size)
        o.hidden = false
      end
      n = n + 1
    end
  end
  return n .. ' halos, 50 m to ' .. 50 * 2 ^ 9 .. ' m'
end
-- columns of halos in the air, one shape per column, at one height (`below` m under the camera) from 500 m to 25 km
-- ahead, so farther ones sit higher on screen; columns spread at a fixed angle. Objects kept and moved next time.
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.airLine({ "halo_White", "halo_lod2_White" })'
local airObjs = {}
function M.airLine(shapes, below, size)
  shapes, below, size = shapes or { 'halo_White', 'halo_lod_White' }, tonumber(below) or 250, tonumber(size) or 1.6
  material('bnfTest_haloLWhite')
  local m = scenetree.findObject('bnfTest_haloLWhite')
  m:setField('doubleSided', 0, '1'); m:flush(); m:reload()
  for _, o in ipairs(airObjs) do o.hidden = true end
  local p, f = core_camera.getPosition(), core_camera.getForward()
  local h = math.sqrt(f.x * f.x + f.y * f.y)
  local fx, fy = f.x / h, f.y / h
  local k = 0
  for _, d in ipairs({ 500, 1000, 2000, 4000, 8000, 16000, 25000 }) do
    for c, shape in ipairs(shapes) do
      k = k + 1
      local side = d * 0.02 * (c - (#shapes + 1) / 2)   -- (right of the heading for later columns)
      local pos = vec3(p.x + fx * d + fy * side, p.y + fy * d - fx * side, p.z - below)
      local path = '/art/shapes/bnf_test/' .. shape .. '.dae'
      local o = airObjs[k]
      if o and o:getField('shapeName', 0) ~= path then o.hidden = true; o = nil end
      if not o then
        o = createObject('TSStatic')
        o:setField('shapeName', 0, path)
        o:setField('collisionType', 0, 'None')
        o.canSave = false
        o:setPosition(pos)
        o:registerObject('')
        scenetree.MissionGroup:addObject(o.obj)
        airObjs[k] = o
      end
      o:setPosition(pos)
      o.scale = vec3(size, size, size)
      o.hidden = false
    end
  end
  return k .. ' halos'
end
-- brightness row: 7 halos left to right `dist` m ahead (at the camera's height minus `below`), halo_b1..7 with
-- materials bnfTest_haloB1..7: the corona material with its colour times mult[i] (default 0.25 .. 16)
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.brightRow(200)'
local rowObjs = {}
local ROW_MULT = { 0.25, 0.5, 1, 2, 4, 8, 16 }
function M.brightRow(dist, below, mults, colour)
  dist, below, mults = tonumber(dist) or 200, tonumber(below) or 30, mults or ROW_MULT
  local r, g, b = (colour or '1 0.85 0.6'):match('([%d.]+) ([%d.]+) ([%d.]+)')
  local p, f = core_camera.getPosition(), core_camera.getForward()
  local h = math.sqrt(f.x * f.x + f.y * f.y)
  local fx, fy = f.x / h, f.y / h
  local gap = dist * 0.06
  for i = 1, 7 do
    local name = 'bnfTest_haloB' .. i
    local m = scenetree.findObject(name)
    if not m then
      m = createObject('Material')
      m:setField('mapTo', 0, name)
      m.canSave = false
      m:registerObject(name)
    end
    local k = mults[i] or 1
    m:setField('diffuseMap', 0, HALO)
    m:setField('diffuseColor', 0, string.format('%g %g %g 1', r * k, g * k, b * k))
    m:setField('emissive', 0, '1')
    m:setField('translucent', 0, '1')
    m:setField('translucentBlendOp', 0, 'AddAlpha')
    m:setField('translucentZWrite', 0, '0')
    m:setField('castShadows', 0, '0')
    m:setField('doubleSided', 0, '1')
    m:flush(); m:reload()
    local side = (i - 4) * gap
    local pos = vec3(p.x + fx * dist + fy * side, p.y + fy * dist - fx * side, p.z - below)
    local o = rowObjs[i]
    if not o then
      o = createObject('TSStatic')
      o:setField('shapeName', 0, '/art/shapes/bnf_test/halo_b' .. i .. '.dae')
      o:setField('collisionType', 0, 'None')
      o.canSave = false
      o:setPosition(pos)
      o:registerObject('')
      scenetree.MissionGroup:addObject(o.obj)
      rowObjs[i] = o
    end
    o:setPosition(pos)
    o.scale = vec3(1.6, 1.6, 1.6)
    o.hidden = false
  end
  return 'row at ' .. dist .. ' m: ' .. table.concat(mults, ' ')
end
-- per-level materials for a halo_dim* shape (tools/halo_dae.py --level-materials): level k (quad 1.41^k) gets the
-- base brightness times 1.41^(-k * b): b = 0 the same at every distance, larger b dimmer far away
--   python3 dev/remote.py lua 'beamngFlightDev_lighttest.dimMaterials("bnfTest_dimB", 0.08, 0.5)'
function M.dimMaterials(prefix, base, b, colour)
  local r, g, bl = (colour or '1 0.85 0.6'):match('([%d.]+) ([%d.]+) ([%d.]+)')
  for k = 0, 12 do
    local name = prefix .. '_L' .. k
    local m = scenetree.findObject(name)
    if not m then
      m = createObject('Material')
      m:setField('mapTo', 0, name)
      m.canSave = false
      m:registerObject(name)
    end
    local f = base * math.sqrt(2) ^ (-k * b)
    m:setField('diffuseMap', 0, HALO)
    m:setField('diffuseColor', 0, string.format('%g %g %g 1', r * f, g * f, bl * f))
    m:setField('emissive', 0, '1')
    m:setField('translucent', 0, '1')
    m:setField('translucentBlendOp', 0, 'AddAlpha')
    m:setField('translucentZWrite', 0, '0')
    m:setField('castShadows', 0, '0')
    m:setField('doubleSided', 0, '1')
    m:flush(); m:reload()
  end
end
-- per-level brightness from Allard's law (docs/references/airport-lighting.md): level k is drawn over a band of
-- distances (by its size on screen, tools/halo_dae.py's curve: real size to 12 px, then ^0.25, at least 5 px, steps
-- of 1.41); its brightness is log(E / Et) relative to that at d0, E = I e^(-3 d / vis) / d^2, so it fades to nothing
-- at the light's detection range. I candela, Et lux (2e-7: detection at night), vis m, halo m (the object's scale).
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.physMaterials("bnfTest_dimD", 0.08, 15)'
local STEP, NEAR_PX, EXP, MIN_PX = math.sqrt(2), 12, 0.25, 5
local function aimPx(u) if u >= NEAR_PX then return u end return math.max(MIN_PX, NEAR_PX * (u / NEAR_PX) ^ EXP) end
local function switchU(k)   -- below this u, level k+1 (bisection, bounded)
  local lo, hi = 1e-6, 1e6
  for _ = 1, 200 do
    local mid = math.sqrt(lo * hi)
    if STEP ^ (k + 0.5) * mid < aimPx(mid) then lo = mid else hi = mid end
  end
  return hi
end
function M.physMaterials(prefix, base, I, Et, vis, halo, d0, colour)
  I, Et, vis, halo, d0 = I or 15, Et or 2e-7, vis or 40000, halo or 1.6, d0 or 200
  local vm = GFXDevice.getVideoMode()
  local f = vm.height / 2 / math.tan(core_camera.getFovRad() / 2)   -- (vertical FOV: pixels per unit at 1 m)
  local function E(d) return I * math.exp(-3 * d / vis) / (d * d) end
  local ref = math.log10(E(d0) / Et)
  local r, g, bl = (colour or '1 0.85 0.6'):match('([%d.]+) ([%d.]+) ([%d.]+)')
  local out = {}
  for k = 0, 12 do
    local hiU = k == 0 and halo * f / 50 or switchU(k - 1)
    local loU = k == 12 and hiU / 2 or switchU(k)
    local d = halo * f / math.sqrt(hiU * loU)
    local fac = math.max(0, math.min(1, math.log10(math.max(E(d), 1e-30) / Et) / ref))
    out[#out + 1] = string.format('L%d %.1f km %.2f', k, d / 1000, fac)
    local name = prefix .. '_L' .. k
    local m = scenetree.findObject(name)
    if not m then
      m = createObject('Material')
      m:setField('mapTo', 0, name)
      m.canSave = false
      m:registerObject(name)
    end
    local c = base * fac
    m:setField('diffuseMap', 0, HALO)
    m:setField('diffuseColor', 0, string.format('%g %g %g 1', r * c, g * c, bl * c))
    m:setField('emissive', 0, '1')
    m:setField('translucent', 0, '1')
    m:setField('translucentBlendOp', 0, 'AddAlpha')
    m:setField('translucentZWrite', 0, '0')
    m:setField('castShadows', 0, '0')
    m:setField('doubleSided', 0, '1')
    m:flush(); m:reload()
  end
  return out
end
function M.rowHide() for _, o in ipairs(rowObjs) do o.hidden = true end end
function M.airHide() for _, o in ipairs(airObjs) do o.hidden = true end end
function M.lodHide() for _, o in ipairs(lodObjs) do o.hidden = true end end

function M.probeResult() return probe and { left = probe.left, flips = probe.flips, us = probe.flipUs / math.max(1, probe.flips) } end

function M.rampResults() return ramp and ramp.results or M.lastRamp end

local updateBase = M.onUpdate
M.onUpdate = function(dtReal)
  updateBase(dtReal)
  local ok, err = pcall(benchUpdate, dtReal)
  if not ok then out('E', 'bench: ' .. tostring(err)); M.benchStop() end
  ok, err = pcall(rampUpdate, dtReal)
  if not ok then out('E', 'ramp: ' .. tostring(err)); M.rampStop('error') end
  pcall(marksUpdate)
  ok, err = pcall(probeUpdate, dtReal)
  if not ok then out('E', 'hideProbe: ' .. tostring(err)); probe = nil end
  ok, err = pcall(tearUpdate)
  if not ok then out('E', 'teardown: ' .. tostring(err)); tear = nil end
end

M.onExtensionUnloaded = function() M.rampStop('unloaded'); M.meshStop(); M.bbStop(); M.benchStop() end

-- a rebase moves the game's coordinates: placed again from the data
function M.onBeamNGEarthRebased()
  if lights or pending then out('I', 'rebase: stopped (start again)'); M.stop() end
  M.meshStop()
end

return M
