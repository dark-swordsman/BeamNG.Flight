-- The autopilot's GE side (docs/feature-specs/autopilot.md): modes, bugs and the outer loops. Plane-agnostic: it reads
-- the flight state (fields.lua) and the plane's profile (planes/), and sends targets to the vehicle-side inner loops,
-- beamngFlight_ap (lua/vehicle/extensions/beamngFlight/ap.lua). Driven by beamngFlight_core.
--
-- How the modes behave (as real autopilots do: docs/references/autopilot.md). One lateral mode and one vertical mode
-- are active at a time (green on the PFD); a mode can also be *armed* (white): waiting to take over by itself.
--   Lateral:  ROL  wings level (the default)
--             HDG  turn to and hold the heading bug
--             NAV  follow the navigator's active leg. Pressed within one CDI dot of the leg it's active at once;
--                  further off it's armed, and HDG / ROL keeps flying (the pilot sets an intercept heading) until
--                  the plane closes on the leg within its turn's lead, then NAV takes over (navArmedCaptures).
--   Vertical: PIT  hold the pitch (the default)
--             ALT  hold the altitude it was pressed at (ap.altHold), not the altitude bug
--             VS   hold a vertical speed (the VS bug)
--             FLC  "flight level change": climb or descend toward the altitude bug holding an airspeed (the SPD bug)
--                  with pitch; the power sets how fast. With SPD on, the throttle goes to full / idle (THR).
--             ALTS the level-off onto the altitude bug. The bug ("preselect") is a target, not a mode: in PIT, VS
--                  and FLC, ALTS is armed whenever the bug is set and away from the current altitude; it becomes
--                  active as the plane closes on it, and within ALT_BAND turns into ALT holding the bug
--                  (updateVertical).
-- So to change altitude: set the bug, then VS or FLC. Pressing the button of the active mode goes back to ROL / PIT.
--
-- SPD, the auto-throttle, is a separate function (as real ones: docs/references/autopilot.md): it holds the SPD bug
-- with the throttle with the autopilot on or off, and an autopilot disconnect leaves it running. It turns off with SPD
-- again, or by itself (the pilot moving the throttle, landed, vehicle reset): then an amber SPD OFF caution stays on
-- the PFD until the pilot presses SPD to acknowledge it (a manual SPD off shows it for ATOFF_MANUAL_S).
--
-- YD, the yaw damper (#4), is separate as well, and works as on a real light-jet autopilot (docs/references/
-- autopilot.md, "Yaw damper and turn coordination"): AP engages the autopilot and the yaw damper together; YD engages
-- the yaw damper alone; AP pressed again turns off the autopilot only, and YD pressed while on turns off both. The
-- autopilot disconnecting by itself (the pilot's stick, attitude limits) leaves the yaw damper on. Only for planes
-- whose profile has a yawSign; the vehicle side (ap.lua) says how it flies. Turning off flashes an amber YD on the
-- PFD for YDOFF_S.

local M = {}

local VEH_EXT = 'beamngFlight_ap'
local SEND_S = 1 / 30
local MSG_S = 5
local LOW_SPD_MARGIN = 3   -- m/s: LOW SPD shows this far above protectIas, since the protection acts on the speed
                          -- trend before speed gets there (planes held 3-6 kt above it, 2026-12-04)
local FT, FPM = 0.3048, 0.00508   -- metres per foot, m/s per ft/min
local KT = 0.514444               -- m/s per knot
local NAV_INTERCEPT = 30          -- NAV: deg of intercept angle per nm off the leg
local NAV_MAX_INTERCEPT = 45      -- NAV: the most
local NAV_CAPTURE_PAD = 100       -- m: armed NAV captures this much before the turn's lead, and always this close to the leg
local GRAVITY = 9.81
local HDG_TAU_S = 6               -- HDG / NAV: default roll-out time constant (profile hdgTau), see bankForHeading
local ALT_BAND = 50 * FT          -- ALTS becomes ALT this close to the bug; VS / FLC / PIT this close capture it at once
local ALTS_DECEL = 0.1 * 9.81    -- m/s²: the most the level-off slows the climb / descent (0.1 g; ours, not documented)
-- ALTS starts only on a vertical speed it can believe: one that met the capture condition on ALTS_CONFIRM frames in
-- a row and is under VS_PLAUSIBLE. A one-frame glitch (a BeamNG.Earth rebase read 17,000 ft/min, once 1.9 million;
-- #117) then can't start the level-off thousands of feet early. Ours: real air data computers check their outputs for
-- reasonableness, but no documented figure.
local ALTS_CONFIRM = 2
local VS_PLAUSIBLE = 300          -- m/s (~59,000 ft/min): faster than any plane climbs or dives
-- LATER: find out how real units shape the altitude capture (g limit, lead from vertical speed; certification or
-- design documents, e.g. autopilot performance standards) and record it in docs/references/autopilot.md
local ATOFF_MANUAL_S = 5          -- SPD switched off by the pilot: the SPD OFF caution shows this long
local YDOFF_S = 5                 -- YD turned off: the amber YD flashes this long (as the G1000 guide, p. 441)
local FLASH_S = 10                -- an armed mode that becomes active flashes this long on the PFD (as real units)
-- Resume after a reload: the state is saved to RESUME_FILE every SAVE_S and on unload; after a reload of our code
-- (or Ctrl+L), a snapshot younger than RESUME_MAX_AGE_S (wall clock) for the same vehicle restores the bugs and, if it
-- was engaged, engages again in the same modes once the plane's data is back (waiting up to RESUME_WAIT_S).
local RESUME_FILE = '/settings/beamngFlight/apresume.json'
local SAVE_S = 2
local RESUME_MAX_AGE_S = 60
local RESUME_WAIT_S = 20

local log = function() end
local ap = {
  engaged = false, pending = false,   -- pending: engage sent, the vehicle hasn't confirmed yet
  lat = 'ROL', vert = 'PIT',
  latArmed = nil, vertArmed = nil,     -- armed modes: 'NAV' / 'ALTS' or 'ALT' (shown white on the PFD)
  flash = { lat = 0, vert = 0 },       -- s left of the flash after an armed mode became active
  hdg = nil, alt = nil, vs = 500 * FPM, -- bugs: deg true, m, m/s (alt: the altitude preselect, a target)
  altHold = nil,                       -- m: what ALT holds (the altitude when pressed, or the bug after ALTS)
  thr = nil,                           -- FLC with SPD: 'CLB' (full power) / 'IDLE', shown as THR
  spd = nil, at = false,               -- auto-throttle: the IAS bug (m/s) and whether SPD holds it
  atAlert = nil,                       -- SPD OFF caution: { left = s, or math.huge until acknowledged }
  yd = false, ydAlert = 0,             -- yaw damper on; s left of the amber YD after it turned off
  pitchHold = 0,
  lowSpeed = false,                    -- near or below the profile's protectIas: the protection may be acting
  rollT = 0,                           -- the bank target sent last (rate limited)
  msg = nil,
}
local prof, profModel = nil, nil
-- What the current plane's profile allows, looked up once per plane model (not only on engaging), so the panel can
-- say before the pilot presses anything that a plane has no vertical modes or no SPD (#66). model = false: not looked
-- up yet.
-- LATER: this is the seed of one capability record for any aircraft (detected, then class default, then the plane's
-- profile), owned by the core so the PFD, MFD and alerts read it too; the UI reads flags, never plane names (#51)
local look = { model = false }
local prevModel   -- the model the message line was last about (see M.update)
local sendIn = 0
local saveIn = 0
local resume, resumeWait = nil, 0   -- the snapshot to restore after a reload

local function clamp(x, lo, hi) return math.min(hi, math.max(lo, x)) end
local function wrap180(d) return (d + 540) % 360 - 180 end

-- HDG and NAV: the bank that turns the plane onto a heading (or track) err degrees away. Real heading capture banks in
-- proportion to the heading error, limited, with the gain scheduled with airspeed (docs/references/autopilot.md,
-- [FAA-ADM]): a fixed degrees-of-bank-per-degree slowed the roll-out the faster the plane flew (737 at 270 kt: 18 s
-- from 6 deg to 2, #128). So the error asks for a turn rate, err / tau (the roll-out time constant: the error shrinks
-- to about a third every tau seconds), and the bank is what that rate needs at the true airspeed,
-- tan(bank) = TAS x rate / g, limited to the bank limit. Large errors hit the limit: a constant-bank turn, as in the
-- reference beyond about 15 deg.
local function bankForHeading(err, f, prof, L)
  local tas = f.tas or f.ias or 0
  local rate = math.rad(err) / (prof.hdgTau or HDG_TAU_S)
  return clamp(math.deg(math.atan(tas * rate / GRAVITY)), -L.bank, L.bank)
end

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

local function save(ctx)
  local ok, err = pcall(jsonWriteFile, RESUME_FILE, {
    t = os.time(), vehId = ctx.vehId, engaged = ap.engaged or ap.pending, lat = ap.lat, vert = ap.vert,
    latArmed = ap.latArmed, hdg = ap.hdg, alt = ap.alt, altHold = ap.altHold, vs = ap.vs, pitchHold = ap.pitchHold,
    spd = ap.spd, at = ap.at, yd = ap.yd })
  if not ok then log('E', 'autopilot: saving ' .. RESUME_FILE .. ' failed: ' .. tostring(err)) end
end

-- SPD off. automatic: it cut itself (the caution stays until acknowledged); otherwise the pilot switched it off
local function atOff(ctx, reason, automatic)
  if not ap.at then return end
  ap.at, ap.thr = false, nil
  ap.atAlert = { left = automatic and math.huge or ATOFF_MANUAL_S }
  if not automatic and ctx.veh then send(ctx.veh, string.format('if %s then %s.atDisengage(%q) end', VEH_EXT, VEH_EXT, reason)) end
  say('SPD off (' .. reason .. ')' .. (automatic and ': press SPD to acknowledge' or ''))
  save(ctx)
end

local NO_CONTROLS = "this vehicle's controls aren't known"   -- (no airplaneSurfaces, no profile: core.lua vehicleInfo)

-- SPD on: needs a plane flying, and a profile that maps its throttle. Doesn't need the autopilot.
local function engageAt(ctx, flight)
  local f = flight and flight.fields or {}
  if not ctx.veh then say('SPD: no vehicle'); return false end
  if not ctx.plane then say('SPD: ' .. NO_CONTROLS); return false end
  local p, name = prof, profModel
  if not (p and (ap.engaged or ap.pending)) then p, name = loadProfile(ctx.model) end
  if not p then say('SPD: no plane profile'); return false end
  if not p.throttle then say('SPD: no throttle mapping for ' .. tostring(ctx.model) .. ' (planes/<model>.lua throttle)'); return false end
  if (f.ias or 0) < p.limits.minIas then
    say(string.format('SPD: too slow to engage (%.0f kt, needs %.0f)', (f.ias or 0) * 1.943844, p.limits.minIas * 1.943844))
    return false
  end
  prof, profModel = p, name
  ap.spd = ap.spd or (f.ias and math.floor(f.ias / KT + 0.5) * KT)
  if not ap.spd then say('SPD: no airspeed'); return false end
  send(ctx.veh, string.format('if not %s then extensions.load(%q) end; %s.atEngage(%s)', VEH_EXT, VEH_EXT, VEH_EXT, luaLiteral(p)))
  ap.at, ap.atAlert = true, nil
  log('I', 'autopilot: SPD on (' .. tostring(p.name) .. ')')
  return true
end

-- YD off. automatic: the vehicle turned it off itself (already off there)
local function ydOff(ctx, reason, automatic)
  if not ap.yd then return end
  ap.yd, ap.ydAlert = false, YDOFF_S
  if not automatic and ctx.veh then send(ctx.veh, string.format('if %s then %s.ydDisengage(%q) end', VEH_EXT, VEH_EXT, reason)) end
  say('YD off (' .. reason .. ')')
  save(ctx)
end

-- YD on: needs a plane flying and a profile with a yawSign. quiet: from AP, which engages it when the plane has one
-- and says nothing when it hasn't (the panel shows YD dimmed)
local function engageYd(ctx, flight, quiet)
  if ap.yd then return true end
  local f = flight and flight.fields or {}
  local function no(msg) if not quiet then say(msg) end; return false end
  if not ctx.veh then return no('YD: no vehicle') end
  if not ctx.plane then return no('YD: ' .. NO_CONTROLS) end
  local p, name = prof, profModel
  if not (p and (ap.engaged or ap.pending or ap.at)) then p, name = loadProfile(ctx.model) end
  if not p then return no('YD: no plane profile') end
  if not p.yawSign then return no('YD: no yaw damper for ' .. tostring(ctx.model) .. ' (planes/<model>.lua yawSign)') end
  if (f.ias or 0) < p.limits.minIas then
    return no(string.format('YD: too slow to engage (%.0f kt, needs %.0f)', (f.ias or 0) * 1.943844, p.limits.minIas * 1.943844))
  end
  prof, profModel = p, name
  send(ctx.veh, string.format('if not %s then extensions.load(%q) end; %s.ydEngage(%s)', VEH_EXT, VEH_EXT, VEH_EXT, luaLiteral(p)))
  ap.yd, ap.ydAlert = true, 0
  if quiet then log('I', 'autopilot: YD on (' .. tostring(p.name) .. ')') else say('YD on') end
  return true
end

-- the autopilot off (SPD stays on: it's a separate function), except when our code unloads
local function disengage(ctx, reason)
  if reason == 'mod unloaded' then ap.at, ap.yd = false, false end
  if not (ap.engaged or ap.pending) then return end
  ap.engaged, ap.pending = false, false
  ap.latArmed, ap.vertArmed, ap.thr = nil, nil, nil
  if ctx.veh then send(ctx.veh, string.format('if %s then %s.disengage(%q) end', VEH_EXT, VEH_EXT, reason)) end
  say('off (' .. reason .. ')')
  if reason ~= 'mod unloaded' then save(ctx) end   -- (switched off on purpose: don't come back after a reload)
end

local function engage(ctx, flight)
  if ap.engaged or ap.pending then return true end
  local f = flight and flight.fields or {}
  if not ctx.veh then say('no vehicle'); return false end
  if not ctx.plane then say(NO_CONTROLS); return false end
  if not (f.roll and f.pitch and f.heading) then say('no attitude yet (plane probe not ok)'); return false end
  local p, name = loadProfile(ctx.model)
  if not p then say('no plane profile, not even planes/default.lua'); return false end
  if (f.ias or 0) < p.limits.minIas then
    say(string.format('too slow to engage (%.0f kt, needs %.0f)', (f.ias or 0) * 1.943844, p.limits.minIas * 1.943844))
    return false
  end
  prof, profModel = p, name
  ap.lat, ap.vert = 'ROL', p.pitchSign and 'PIT' or 'NONE'
  ap.latArmed, ap.vertArmed, ap.thr = nil, nil, nil
  ap.flash = { lat = 0, vert = 0 }
  ap.pitchHold, ap.rollT = f.pitch, f.roll
  ap.pending = true
  send(ctx.veh, string.format('if not %s then extensions.load(%q) end; %s.engage(%s)', VEH_EXT, VEH_EXT, VEH_EXT,
    luaLiteral(p)))
  log('I', 'autopilot: engaging with profile ' .. tostring(name) .. ' (' .. tostring(p.name) .. ')')
  engageYd(ctx, flight, true)   -- (AP brings the yaw damper with it, as real units)
  return true
end

-- ---- called by the core ---------------------------------------------------------------------------

function M.init(logFn)
  log = logFn
  local ok, t = pcall(jsonReadFile, RESUME_FILE)
  if ok and type(t) == 'table' and tonumber(t.t) and os.time() - t.t <= RESUME_MAX_AGE_S then
    resume, resumeWait = t, RESUME_WAIT_S
    log('I', 'autopilot: will resume (' .. (t.engaged and 'engaged' or 'bugs only') .. ') once vehicle ' ..
      tostring(t.vehId) .. ' sends data')
  end
end

-- after a reload: the same vehicle, a plane, data flowing: restore the bugs, engage, restore the modes
local function tryResume(dt, ctx, flight)
  resumeWait = resumeWait - dt
  if resumeWait <= 0 then log('I', 'autopilot: not resumed (no plane data in ' .. RESUME_WAIT_S .. ' s)'); resume = nil; return end
  if not ctx.vehId then return end
  if ctx.vehId ~= resume.vehId then log('I', 'autopilot: not resumed (another vehicle)'); resume = nil; return end
  local f = flight and flight.fields or {}
  if ctx.plane ~= true or not (f.roll and f.pitch and f.heading and f.ias) then return end
  local r = resume
  resume = nil
  ap.hdg, ap.alt, ap.vs, ap.spd = tonumber(r.hdg), tonumber(r.alt), tonumber(r.vs) or ap.vs, tonumber(r.spd)
  if r.at == true and ap.spd then engageAt(ctx, flight) end
  if r.yd == true then engageYd(ctx, flight, true) end
  if not r.engaged then log('I', 'autopilot: bugs restored after a reload' .. (ap.at and ', SPD on' or '')); return end
  if not engage(ctx, flight) then return end   -- (engage says why)
  local leg = flight.nav and flight.nav.dtk
  ap.lat = r.lat == 'HDG' and ap.hdg and 'HDG' or r.lat == 'NAV' and leg and 'NAV' or 'ROL'
  ap.latArmed = r.latArmed == 'NAV' and leg and ap.lat ~= 'NAV' and 'NAV' or nil
  if prof.pitchSign then
    ap.altHold = tonumber(r.altHold)
    ap.vert = (r.vert == 'ALT' and ap.altHold) and 'ALT' or (r.vert == 'ALTS' and ap.alt) and 'ALTS'
      or (r.vert == 'FLC' and ap.alt and ap.spd) and 'FLC' or r.vert == 'VS' and 'VS' or 'PIT'
    ap.pitchHold = tonumber(r.pitchHold) or f.pitch
  end
  log('I', 'autopilot: resuming after a reload (' .. ap.lat .. ' / ' .. ap.vert .. (ap.at and ' / SPD' or '') .. ')')
end

-- the altitude bug moved: while ALTS is levelling off onto it, go back to PIT with ALTS armed for the new value (as
-- real units); in ALT nothing changes (ALT holds its own altitude)
local function bugMoved(f)
  if (ap.engaged or ap.pending) and ap.vert == 'ALTS' then ap.vert = 'PIT'; ap.pitchHold = f.pitch or ap.pitchHold end
end

-- commands from the panel and the key bindings
function M.command(name, arg, ctx, flight)
  local f = flight and flight.fields or {}
  arg = tonumber(arg) or 0
  local ftAlt = function() return f.alt and math.floor(f.alt / FT / 10 + 0.5) * 10 * FT end  -- (to 10 ft)
  if name == 'toggle' then
    if ap.engaged or ap.pending then disengage(ctx, 'pilot') else engage(ctx, flight) end
  elseif name == 'nav' then
    -- NAV: follow the navigator's active leg (nav.lua). Like real units it needs a leg to couple to. Pressed again
    -- (armed or active): off.
    local on = ap.engaged or ap.pending
    if on and ap.lat == 'NAV' then ap.lat = 'ROL'; return end
    if on and ap.latArmed == 'NAV' then ap.latArmed = nil; say('NAV disarmed'); return end
    local nav = flight and flight.nav
    if not (nav and nav.dtk) then say('NAV: no active leg (direct-to or a flight plan)'); return end
    if not engage(ctx, flight) then return end
    -- within one CDI dot (half the full scale): active at once; further off: armed (docs/references/autopilot.md)
    if nav.xtk and nav.cdiScale and math.abs(nav.xtk) < nav.cdiScale / 2 then ap.lat = 'NAV'
    else ap.latArmed = 'NAV'; say(string.format('NAV armed (%.1f nm off the leg): fly an intercept with HDG', math.abs(nav.xtk or 0) / 1852)) end
  elseif name == 'hdg' then
    -- HDG cancels an active NAV; an armed NAV stays armed (HDG flies the intercept until NAV captures)
    if not engage(ctx, flight) then return end
    if ap.lat == 'HDG' then ap.lat = 'ROL' else
      ap.hdg = ap.hdg or (f.heading and math.floor(f.heading + 0.5) % 360)
      ap.lat = ap.hdg and 'HDG' or 'ROL'
    end
  elseif name == 'alt' or name == 'vs' or name == 'flc' then
    -- what the plane can't do at all is said first, before engaging: otherwise ALT on a plane without a profile
    -- engaged the autopilot in ROL and only then refused (or, parked, answered "too slow" instead; #66)
    if look.isPlane and look.model == ctx.model and not look.vertical then
      say(look.generic and 'vertical modes need a profile for ' .. tostring(ctx.model)
          or 'vertical modes need pitchSign in the profile for ' .. tostring(ctx.model)); return
    end
    if not engage(ctx, flight) then return end
    if not (prof and prof.pitchSign) then
      say((profModel == 'default' and 'vertical modes need a profile for ' or 'vertical modes need pitchSign in the profile for ')
        .. tostring(ctx.model)); return
    end
    local mode = name:upper()
    local nearBug = ap.alt and f.alt and math.abs(ap.alt - f.alt) <= ALT_BAND
    if ap.vert == mode then ap.vert = 'PIT'; ap.pitchHold = f.pitch or ap.pitchHold
    elseif mode == 'ALT' then
      -- ALT holds where the plane is now, whatever the bug says (to change altitude: the bug, then VS or FLC)
      ap.altHold = ftAlt() or ap.altHold
      ap.vert = ap.altHold and 'ALT' or ap.vert
    elseif mode == 'VS' then
      ap.vs = f.vs and math.floor(f.vs / FPM / 100 + 0.5) * 100 * FPM or ap.vs; ap.vert = 'VS'
      if nearBug then say('VS: the altitude bug is at the current altitude, so it is held (set the bug first)') end
    else
      -- FLC: pitch holds the SPD bug toward the altitude bug (updateVertical). Which speed: with SPD on, the bug as
      -- set (an airliner's flight level change uses the selected speed, and our SPD is its auto-throttle); with SPD
      -- off, the current IAS (a GA unit without an auto-throttle: G1000 guide p. 419). Syncing with SPD on picked up
      -- whatever a gust left (±5 kt) and the pilot reset it every time (2026-12-06).
      -- LATER: per aircraft (GA / airliner), #51
      if not ap.alt then say('FLC: set the altitude bug first'); return end
      if not f.ias then say('FLC: no airspeed'); return end
      if not (ap.at and ap.spd) then ap.spd = math.floor(f.ias / KT + 0.5) * KT end
      ap.vert = 'FLC'
      if nearBug then say('FLC: the altitude bug is at the current altitude, so it is held (set the bug first)') end
    end
  elseif name == 'yd' then
    -- YD: the yaw damper alone; pressed while on, the yaw damper and the autopilot off (G1000 guide, pp. 440-441)
    if ap.yd then ydOff(ctx, 'pilot', false); disengage(ctx, 'YD pressed')
    else engageYd(ctx, flight, false) end
  elseif name == 'spd' then
    -- SPD: the auto-throttle holds the speed bug, autopilot or not. Pressed while the SPD OFF caution from an
    -- automatic disconnect shows: acknowledges it (as a real disconnect switch cancels the caution); next press: on.
    if ap.at then atOff(ctx, 'pilot', false)
    elseif ap.atAlert and ap.atAlert.left == math.huge then ap.atAlert = nil; say('SPD OFF acknowledged')
    else engageAt(ctx, flight) end
  elseif name == 'spdBug' then
    local base = ap.spd or (f.ias and math.floor(f.ias / KT + 0.5) * KT)
    if base then ap.spd = math.max(0, base + arg * KT) end
  elseif name == 'spdSync' then
    if f.ias then ap.spd = math.floor(f.ias / KT + 0.5) * KT end
  elseif name == 'hdgBug' then
    ap.hdg = math.floor(((ap.hdg or f.heading or 0) + arg) % 360 + 0.5) % 360
  elseif name == 'altBug' then
    local base = ap.alt or ftAlt()
    if base then ap.alt = math.max(0, base + arg * FT) end
    bugMoved(f)
  elseif name == 'vsBug' then
    ap.vs = clamp(ap.vs + arg * FPM, -4000 * FPM, 4000 * FPM)
  elseif name == 'hdgSet' then   -- (to a value: e.g. the direct-to bearing)
    ap.hdg = math.floor(arg % 360 + 0.5) % 360
  -- set a bug to a value, in the panel's units (ft, kt, ft/min): for scripts such as the dev mod's test pilot (#123)
  elseif name == 'altSet' then
    ap.alt = math.max(0, arg) * FT
    bugMoved(f)
  elseif name == 'spdSet' then
    ap.spd = math.max(0, arg) * KT
  elseif name == 'vsSet' then
    ap.vs = clamp(arg * FPM, -4000 * FPM, 4000 * FPM)
  elseif name == 'hdgSync' then
    if f.heading then ap.hdg = math.floor(f.heading + 0.5) % 360 end
  elseif name == 'altSync' then
    ap.alt = ftAlt() or ap.alt
    bugMoved(f)
  else
    log('W', 'autopilot: unknown command ' .. tostring(name))
  end
end

-- from the vehicle: kind 'on' (engage confirmed) or 'off' (it disconnected itself, msg = why)
function M.report(vehId, kind, msg, ctx)
  if vehId ~= ctx.vehId then return end
  if kind == 'warn' then say(tostring(msg)); return end
  if kind == 'atOff' then atOff(ctx, tostring(msg), true); return end
  if kind == 'ydOff' then ydOff(ctx, tostring(msg), true); return end
  if kind == 'on' then
    if ap.pending then ap.pending, ap.engaged = false, true; say('on (' .. tostring(prof and prof.name) .. ')') end
  elseif kind == 'off' then
    -- (SPD isn't touched: the vehicle reports it separately when it stops too)
    if ap.engaged or ap.pending then ap.engaged, ap.pending = false, false; ap.latArmed, ap.vertArmed, ap.thr = nil, nil, nil; say('off (' .. tostring(msg) .. ')'); save(ctx) end
  end
end

-- the player's vehicle changed or was replaced: whatever was engaged is gone with it
function M.vehicleChanged(ctx)
  if ap.engaged or ap.pending then
    ap.engaged, ap.pending = false, false
    say('off (vehicle changed)')
  end
  ap.hdg, ap.alt, ap.spd, ap.at, ap.atAlert = nil, nil, nil, false, nil
  ap.yd, ap.ydAlert = false, 0
  ap.altHold, ap.latArmed, ap.vertArmed, ap.thr = nil, nil, nil, nil
end

-- Armed NAV takes over when the plane is about to reach the leg: closing on it, and within the distance a turn onto
-- it takes (the lead, R·(1 − cos Δ): R the turn radius at this ground speed and the profile's bank limit, Δ the angle
-- between the ground track and the leg) plus NAV_CAPTURE_PAD. Real units don't document their rule; this one is ours.
-- LATER: look for how real units decide a course capture (as for ALTS_DECEL) and follow it
-- Parallel or flying away: stays armed.
local function navArmedCaptures(f, nav, L)
  local xtk = nav.xtk
  if not xtk then return false end
  if math.abs(xtk) <= NAV_CAPTURE_PAD then return true end
  local gs, trk = f.gs, f.track
  if not (gs and trk) or gs < 5 then return false end
  local d = math.rad(wrap180(trk - nav.dtk))
  if -xtk * math.sin(d) <= 0 then return false end   -- not closing (xtk > 0: right of the leg)
  local r = gs * gs / (GRAVITY * math.tan(math.rad(math.max(5, L.bank))))
  return math.abs(xtk) <= r * (1 - math.cos(d)) + NAV_CAPTURE_PAD
end

-- The vertical speed that levels off onto an altitude err metres away. Near it, altGain × distance (the rate decays
-- smoothly to zero); further out, where that would slow the plane harder than ALTS_DECEL, a curve that slows at exactly
-- ALTS_DECEL (√(2·a·(d − d1/2))). The two meet at d1 = a / altGain² with the same rate and the same deceleration, so
-- there's no kink. Uncapped, so ALTS can start from a fast FLC descent: capped at maxVs, the target jumped from -15 to
-- -5 m/s and the nose leapt 18° (2026-12-06).
local function levelOffRate(err)
  local d, k, a = math.abs(err), prof.altGain, ALTS_DECEL
  local d1 = a / (k * k)
  local rate = d <= d1 and k * d or math.sqrt(2 * a * (d - d1 / 2))
  return (err < 0 and -1 or 1) * rate
end

-- Arming and capturing the altitude bug (ALTS), each frame. In PIT, VS and FLC with the bug set: within ALT_BAND,
-- ALT holds the bug; closing on it and near enough that the level-off rate (levelOffRate) is no more than the current
-- vertical speed (on ALTS_CONFIRM frames in a row), ALTS becomes active (a smooth level-off: its target starts at the
-- current rate and only shrinks); otherwise ALTS is armed. In ALTS: within ALT_BAND, ALT. (docs/references/autopilot.md)
local altsSeen = 0   -- frames in a row the ALTS capture condition was met (ALTS_CONFIRM)
local function updateVertical(f)
  ap.vertArmed = nil
  local err = ap.alt and f.alt and ap.alt - f.alt
  local function toAlt()
    log('I', string.format('autopilot: %s -> ALT %.0f ft (%.0f ft off, vs %.0f fpm)', ap.vert, ap.alt / FT, err / FT, (f.vs or 0) / FPM))
    ap.vert, ap.altHold = 'ALT', ap.alt
    ap.flash.vert = FLASH_S
  end
  if ap.vert == 'PIT' or ap.vert == 'VS' or ap.vert == 'FLC' then
    if not err then return end
    -- (closing on the bug, at a believable rate, fast enough that the level-off can begin: counted over frames)
    local near = (f.vs or 0) * err > 0 and math.abs(f.vs) < VS_PLAUSIBLE and math.abs(levelOffRate(err)) <= math.abs(f.vs)
    altsSeen = near and altsSeen + 1 or 0
    if math.abs(err) <= ALT_BAND then toAlt()
    elseif altsSeen >= ALTS_CONFIRM then
      altsSeen = 0
      log('I', string.format('autopilot: %s -> ALTS %.0f ft (%.0f ft off, vs %.0f fpm)', ap.vert, ap.alt / FT, err / FT, f.vs / FPM))
      ap.vert, ap.vertArmed = 'ALTS', 'ALT'
      ap.flash.vert = FLASH_S
    else ap.vertArmed = 'ALTS' end
  elseif ap.vert == 'ALTS' then
    altsSeen = 0
    if not err then ap.vert = 'PIT'; ap.pitchHold = f.pitch or ap.pitchHold
    elseif math.abs(err) <= ALT_BAND then toAlt()
    else ap.vertArmed = 'ALT' end
  end
end

function M.update(dt, ctx, flight)
  if ctx.model ~= look.model or ctx.plane ~= look.isPlane then   -- (once per change: loadProfile reads the file; the
    -- vehicle says whether it's a plane after its model is known)
    local p, name = nil, nil
    if ctx.plane and ctx.model then p, name = loadProfile(ctx.model) end
    look = { model = ctx.model, isPlane = ctx.plane, name = p and p.name, generic = name == 'default',
             vertical = p ~= nil and p.pitchSign ~= nil, spd = p ~= nil and p.throttle ~= nil,
             yd = p ~= nil and p.yawSign ~= nil }
    -- the message line stays until the next message (a disconnect reason must stay readable), but one about the
    -- previous vehicle (NO_CONTROLS) doesn't apply to this one
    -- (known model to another known one: while a vehicle reloads its model is briefly unknown)
    if ctx.model and prevModel and ctx.model ~= prevModel then ap.msg = nil end
    prevModel = ctx.model or prevModel
  end
  if resume then tryResume(dt, ctx, flight) end
  saveIn = saveIn - dt
  if saveIn <= 0 and not resume then saveIn = SAVE_S; save(ctx) end
  ap.lowSpeed = false
  ap.thr = nil
  ap.flash.lat, ap.flash.vert = math.max(0, ap.flash.lat - dt), math.max(0, ap.flash.vert - dt)
  ap.ydAlert = math.max(0, ap.ydAlert - dt)
  if ap.atAlert then
    ap.atAlert.left = ap.atAlert.left - dt
    if ap.atAlert.left <= 0 then ap.atAlert = nil end
  end
  sendIn = sendIn - dt
  local sendNow = sendIn <= 0 and ctx.veh ~= nil
  if sendNow then sendIn = SEND_S end
  local function sendSpeed()   -- (SPD's target: the bug, or THR full / idle in FLC)
    if sendNow and ap.at and ap.spd then
      send(ctx.veh, string.format('if %s then %s.setSpeed(%.3f, %s) end', VEH_EXT, VEH_EXT, ap.spd,
        ap.thr and string.format('%q', ap.thr) or 'nil'))
    end
  end
  if sendNow and ap.yd then send(ctx.veh, string.format('if %s then %s.ydKeep() end', VEH_EXT, VEH_EXT)) end
  if not ap.engaged then sendSpeed(); return end
  local f = flight and flight.fields or {}
  local L = prof.limits
  ap.lowSpeed = ap.vert ~= 'NONE' and f.ias ~= nil and f.ias < L.protectIas + LOW_SPD_MARGIN

  -- lateral: a bank target, changed at most bankRate deg/s
  local want = 0
  local nav = flight and flight.nav
  if ap.lat == 'NAV' and not (nav and nav.dtk) then
    ap.lat = 'ROL'
    say('NAV lost (no active leg): wings level')
  end
  if ap.latArmed == 'NAV' then
    if not (nav and nav.dtk) then ap.latArmed = nil; say('NAV disarmed (no active leg)')
    elseif navArmedCaptures(f, nav, L) then
      log('I', string.format('autopilot: NAV captured (%s, xtk %.2f nm, track %.0f, dtk %.0f, gs %.0f kt)', ap.lat,
        nav.xtk / 1852, f.track or -1, nav.dtk, (f.gs or 0) / KT))
      ap.lat, ap.latArmed = 'NAV', nil
      ap.flash.lat = FLASH_S
    end
  end
  if ap.lat == 'HDG' and ap.hdg and f.heading then
    want = bankForHeading(wrap180(ap.hdg - f.heading), f, prof, L)
  elseif ap.lat == 'NAV' then
    -- fly a track, not a heading (wind corrects itself): the leg's DTK plus an intercept angle of NAV_INTERCEPT deg
    -- per nm off the leg (at most NAV_MAX_INTERCEPT), compared with the ground track (heading when slow)
    local intercept = clamp(-nav.xtk / 1852 * NAV_INTERCEPT, -NAV_MAX_INTERCEPT, NAV_MAX_INTERCEPT)
    local trk = f.track or f.heading
    if trk then want = bankForHeading(wrap180(nav.dtk + intercept - trk), f, prof, L) end
  end
  local step = L.bankRate * dt
  ap.rollT = ap.rollT + clamp(want - ap.rollT, -step, step)

  -- vertical: a pitch, a vertical speed or an airspeed target
  if ap.vert ~= 'NONE' then updateVertical(f) end
  local mode, value, dir = 'none', 0, 0
  if ap.vert == 'FLC' and not (ap.alt and ap.spd and f.alt) then ap.vert = 'PIT'; ap.pitchHold = f.pitch or ap.pitchHold end
  if ap.vert == 'PIT' then mode, value = 'pitch', ap.pitchHold
  elseif ap.vert == 'VS' then mode, value = 'vs', ap.vs
  elseif ap.vert == 'FLC' then
    -- climbing or descending toward the bug (it decides which, every frame: never away from it)
    mode, value, dir = 'ias', ap.spd, ap.alt > f.alt and 1 or -1
    -- with SPD on, the auto-throttle gives full power climbing and idle descending (as airliners' auto-throttles;
    -- SPD comes back when ALTS captures).
    -- LATER: a GA unit has no auto-throttle and leaves the power to the pilot; per aircraft (#51)
    if ap.at then ap.thr = dir > 0 and 'CLB' or 'IDLE' end
  elseif ap.vert == 'ALTS' and ap.alt and f.alt then
    mode, value = 'vs', levelOffRate(ap.alt - f.alt)
  elseif ap.vert == 'ALT' and ap.altHold and f.alt then
    -- (capped: ALT pressed in a fast climb brings it back at no more than maxVs)
    mode, value = 'vs', clamp(levelOffRate(ap.altHold - f.alt), -L.maxVs, L.maxVs)
  end

  -- the vehicle's inner loop flies vertical speed in the game's flat world: take BeamNG.Earth's curvature out of a
  -- true VS target (fields.vsCurv: 0 off BeamNG.Earth)
  if mode == 'vs' then value = value - (f.vsCurv or 0) end

  if sendNow then
    send(ctx.veh, string.format('if %s then %s.setTargets(%.3f, %q, %.4f, %d) end', VEH_EXT, VEH_EXT, ap.rollT, mode, value, dir))
  end
  sendSpeed()
end

-- The core is unloading (mod off, or a reload of beamngFlight_core): also unload the vehicle side, so the next
-- engagement loads ap.lua from disk again. Otherwise a core reload kept the old vehicle code running.
function M.stop(ctx)
  if not resume then save(ctx) end   -- (a reload resumes from this)
  disengage(ctx, 'mod unloaded')
  if ctx.veh then send(ctx.veh, string.format('if %s then extensions.unload(%q) end', VEH_EXT, VEH_EXT)) end
end

-- for the UI (units SI, like the flight state)
function M.ui()
  return {
    engaged = ap.engaged, pending = ap.pending, lat = ap.lat, vert = ap.vert,
    latArmed = ap.latArmed, vertArmed = ap.vertArmed, altHold = ap.altHold, thr = ap.thr, atAlert = ap.atAlert ~= nil or nil,
    yd = ap.yd, ydAlert = ap.ydAlert > 0 or nil,
    flashLat = ap.flash.lat > 0 or nil, flashVert = ap.flash.vert > 0 or nil,
    hdg = ap.hdg, alt = ap.alt, vs = ap.vs, spd = ap.spd, at = ap.at, profile = prof and prof.name or nil, msg = ap.msg, lowSpeed = ap.lowSpeed,
    -- the plane's profile before engaging (look): its name, and whether it has the vertical modes and SPD; a vehicle
    -- whose controls we don't know (isPlane false, not just unknown yet) gets noControls, so the panel can say so
    plane = look.model and (look.isPlane and { model = look.model, name = look.name, generic = look.generic,
                                               vertical = look.vertical, spd = look.spd, yd = look.yd }
                            or look.isPlane == false and { model = look.model, noControls = true }) or nil,
  }
end

return M
