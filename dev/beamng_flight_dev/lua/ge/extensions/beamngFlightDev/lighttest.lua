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
            list[#list + 1] = { x = tx + px * off, y = ty + py * off, kind = 'thr', ox = e[3], oy = e[4] }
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
end

-- ---- billboard halos: a camera-facing quad from a shape file (art/shapes/bnf_test/halo_*.dae, node BB::halo:
-- Torque's billboard prefix), one TSStatic per light, instead of the mesh's flat halos ----------------------------
--   python3 dev/remote.py lua 'return beamngFlightDev_lighttest.billboard("KBJC", 0.4, 150, 1.6)'   ... .bbStop()
local bbGroup = nil

function M.bbStop()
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
  for _, l in ipairs(src) do
    local o = createObject('TSStatic')
    o:setField('shapeName', 0, '/art/shapes/bnf_test/halo_' .. (l.kind == 'thr' and 'Green' or 'White') .. '.dae')
    o:setField('collisionType', 0, 'None')
    o:setField('decalType', 0, 'None')
    o.canSave = false
    o:setPosition(vec3(l.x, l.y, l.z + 0.2))
    o.scale = vec3(want.size, want.size, want.size)
    o:registerObject('')
    bbGroup:addObject(o.obj)
  end
  out('I', string.format('billboards: %d halos, %.1f m', #src, want.size))
end

M.onExtensionUnloaded = function() M.meshStop(); M.bbStop() end

-- a rebase moves the game's coordinates: placed again from the data
function M.onBeamNGEarthRebased()
  if lights or pending then out('I', 'rebase: stopped (start again)'); M.stop() end
  M.meshStop()
end

return M
