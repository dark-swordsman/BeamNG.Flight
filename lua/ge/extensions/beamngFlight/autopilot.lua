-- The autopilot's GE side (docs/feature-specs/autopilot.md): modes, bugs and the outer loops. Plane-agnostic: it reads
-- the flight state (fields.lua) and the plane's profile (planes/), and sends targets to the vehicle-side inner loops,
-- beamngFlight_ap (lua/vehicle/extensions/beamngFlight/ap.lua). Driven by beamngFlight_core.

local M = {}

local VEH_EXT = 'beamngFlight_ap'
local SEND_S = 1 / 30
local MSG_S = 5
local LOW_SPD_MARGIN = 3   -- m/s: LOW SPD shows this far above protectIas, since the protection acts on the speed
                          -- trend before speed gets there (planes held 3-6 kt above it, 2026-12-04)
local FT, FPM = 0.3048, 0.00508   -- metres per foot, m/s per ft/min

local log = function() end
local ap = {
  engaged = false, pending = false,   -- pending: engage sent, the vehicle hasn't confirmed yet
  lat = 'ROL', vert = 'PIT',
  hdg = nil, alt = nil, vs = 500 * FPM, -- bugs: deg true, m, m/s
  pitchHold = 0,
  lowSpeed = false,                    -- near or below the profile's protectIas: the protection may be acting
  rollT = 0,                           -- the bank target sent last (rate limited)
  msg = nil,
}
local prof, profModel = nil, nil
local sendIn = 0

local function clamp(x, lo, hi) return math.min(hi, math.max(lo, x)) end
local function wrap180(d) return (d + 540) % 360 - 180 end

local function say(text)
  ap.msg = text
  log('I', 'autopilot: ' .. text)
  guihooks.message('Autopilot: ' .. text, MSG_S, 'beamngFlight.ap')
end

-- a table of numbers / strings / booleans / tables as Lua source (to send a profile to the vehicle VM)
local function luaLiteral(v)
  local t = type(v)
  if t == 'number' then return (v ~= v or v == math.huge or v == -math.huge) and 'nil' or string.format('%.6g', v) end
  if t == 'string' then return string.format('%q', v) end
  if t == 'boolean' then return tostring(v) end
  if t ~= 'table' then return 'nil' end
  local parts = {}
  for k, x in pairs(v) do
    parts[#parts + 1] = '[' .. (type(k) == 'number' and k or string.format('%q', tostring(k))) .. ']=' .. luaLiteral(x)
  end
  return '{' .. table.concat(parts, ',') .. '}'
end

-- the profile for a jbeam model: planes/<model>.lua, else planes/default.lua (read fresh, so edits apply on engage)
local function loadProfile(model)
  for _, name in ipairs({ model, 'default' }) do
    if name then
      local modName = 'beamngFlight/planes/' .. name
      package.loaded[modName] = nil
      local found = FS:fileExists('/lua/ge/extensions/' .. modName .. '.lua')
      if found then
        local ok, p = pcall(require, modName)
        if ok and type(p) == 'table' then return p, name end
        log('E', 'autopilot: profile ' .. modName .. ' failed: ' .. tostring(p))
      end
    end
  end
  return nil
end

local function send(veh, code) veh:queueLuaCommand(code) end

local function disengage(ctx, reason)
  if not (ap.engaged or ap.pending) then return end
  ap.engaged, ap.pending = false, false
  if ctx.veh then send(ctx.veh, string.format('if %s then %s.disengage(%q) end', VEH_EXT, VEH_EXT, reason)) end
  say('off (' .. reason .. ')')
end

local function engage(ctx, flight)
  if ap.engaged or ap.pending then return true end
  local f = flight and flight.fields or {}
  if not ctx.veh then say('no vehicle'); return false end
  if not ctx.plane then say('not a plane'); return false end
  if not (f.roll and f.pitch and f.heading) then say('no attitude yet (plane probe not ok)'); return false end
  local p, name = loadProfile(ctx.model)
  if not p then say('no plane profile, not even planes/default.lua'); return false end
  if (f.ias or 0) < p.limits.minIas then
    say(string.format('too slow to engage (%.0f kt, needs %.0f)', (f.ias or 0) * 1.943844, p.limits.minIas * 1.943844))
    return false
  end
  prof, profModel = p, name
  ap.lat, ap.vert = 'ROL', p.pitchSign and 'PIT' or 'NONE'
  ap.pitchHold, ap.rollT = f.pitch, f.roll
  ap.pending = true
  send(ctx.veh, string.format('if not %s then extensions.load(%q) end; %s.engage(%s)', VEH_EXT, VEH_EXT, VEH_EXT,
    luaLiteral(p)))
  log('I', 'autopilot: engaging with profile ' .. tostring(name) .. ' (' .. tostring(p.name) .. ')')
  return true
end

-- ---- called by the core ---------------------------------------------------------------------------

function M.init(logFn) log = logFn end

-- commands from the panel and the key bindings
function M.command(name, arg, ctx, flight)
  local f = flight and flight.fields or {}
  arg = tonumber(arg) or 0
  local ftAlt = function() return f.alt and math.floor(f.alt / FT / 10 + 0.5) * 10 * FT end  -- (to 10 ft)
  if name == 'toggle' then
    if ap.engaged or ap.pending then disengage(ctx, 'pilot') else engage(ctx, flight) end
  elseif name == 'hdg' then
    if not engage(ctx, flight) then return end
    if ap.lat == 'HDG' then ap.lat = 'ROL' else
      ap.hdg = ap.hdg or (f.heading and math.floor(f.heading + 0.5) % 360)
      ap.lat = ap.hdg and 'HDG' or 'ROL'
    end
  elseif name == 'alt' or name == 'vs' then
    if not engage(ctx, flight) then return end
    if not (prof and prof.pitchSign) then say('vertical modes need a profile for ' .. tostring(ctx.model)); return end
    local mode = name:upper()
    if ap.vert == mode then ap.vert = 'PIT'; ap.pitchHold = f.pitch or ap.pitchHold
    elseif mode == 'ALT' then ap.alt = ap.alt or ftAlt(); ap.vert = ap.alt and 'ALT' or ap.vert   -- (the bug as set)
    else ap.vs = f.vs and math.floor(f.vs / FPM / 100 + 0.5) * 100 * FPM or ap.vs; ap.vert = 'VS' end
  elseif name == 'hdgBug' then
    ap.hdg = math.floor(((ap.hdg or f.heading or 0) + arg) % 360 + 0.5) % 360
  elseif name == 'altBug' then
    local base = ap.alt or ftAlt()
    if base then ap.alt = math.max(0, base + arg * FT) end
  elseif name == 'vsBug' then
    ap.vs = clamp(ap.vs + arg * FPM, -4000 * FPM, 4000 * FPM)
  elseif name == 'hdgSet' then   -- (to a value: e.g. the direct-to bearing)
    ap.hdg = math.floor(arg % 360 + 0.5) % 360
  elseif name == 'hdgSync' then
    if f.heading then ap.hdg = math.floor(f.heading + 0.5) % 360 end
  elseif name == 'altSync' then
    ap.alt = ftAlt() or ap.alt
  else
    log('W', 'autopilot: unknown command ' .. tostring(name))
  end
end

-- from the vehicle: kind 'on' (engage confirmed) or 'off' (it disconnected itself, msg = why)
function M.report(vehId, kind, msg, ctx)
  if vehId ~= ctx.vehId then return end
  if kind == 'on' then
    if ap.pending then ap.pending, ap.engaged = false, true; say('on (' .. tostring(prof and prof.name) .. ')') end
  elseif kind == 'off' then
    if ap.engaged or ap.pending then ap.engaged, ap.pending = false, false; say('off (' .. tostring(msg) .. ')') end
  end
end

-- the player's vehicle changed or was replaced: whatever was engaged is gone with it
function M.vehicleChanged(ctx)
  if ap.engaged or ap.pending then
    ap.engaged, ap.pending = false, false
    say('off (vehicle changed)')
  end
  ap.hdg, ap.alt = nil, nil
end

function M.update(dt, ctx, flight)
  ap.lowSpeed = false
  if not ap.engaged then return end
  local f = flight and flight.fields or {}
  local L = prof.limits
  ap.lowSpeed = ap.vert ~= 'NONE' and f.ias ~= nil and f.ias < L.protectIas + LOW_SPD_MARGIN

  -- lateral: a bank target, changed at most bankRate deg/s
  local want = 0
  if ap.lat == 'HDG' and ap.hdg and f.heading then
    want = clamp(prof.hdgGain * wrap180(ap.hdg - f.heading), -L.bank, L.bank)
  end
  local step = L.bankRate * dt
  ap.rollT = ap.rollT + clamp(want - ap.rollT, -step, step)

  -- vertical: a pitch or a vertical speed target
  local mode, value = 'none', 0
  if ap.vert == 'PIT' then mode, value = 'pitch', ap.pitchHold
  elseif ap.vert == 'VS' then mode, value = 'vs', ap.vs
  elseif ap.vert == 'ALT' and ap.alt and f.alt then
    mode, value = 'vs', clamp(prof.altGain * (ap.alt - f.alt), -L.maxVs, L.maxVs)
  end

  sendIn = sendIn - dt
  if sendIn <= 0 and ctx.veh then
    sendIn = SEND_S
    send(ctx.veh, string.format('if %s then %s.setTargets(%.3f, %q, %.4f) end', VEH_EXT, VEH_EXT, ap.rollT, mode, value))
  end
end

-- The core is unloading (mod off, or a reload of beamngFlight_core): also unload the vehicle side, so the next
-- engagement loads ap.lua from disk again. Otherwise a core reload kept the old vehicle code running.
function M.stop(ctx)
  disengage(ctx, 'mod unloaded')
  if ctx.veh then send(ctx.veh, string.format('if %s then extensions.unload(%q) end', VEH_EXT, VEH_EXT)) end
end

-- for the UI (units SI, like the flight state)
function M.ui()
  return {
    engaged = ap.engaged, pending = ap.pending, lat = ap.lat, vert = ap.vert,
    hdg = ap.hdg, alt = ap.alt, vs = ap.vs, profile = prof and prof.name or nil, msg = ap.msg, lowSpeed = ap.lowSpeed,
    vertical = prof == nil or prof.pitchSign ~= nil,
  }
end

return M
