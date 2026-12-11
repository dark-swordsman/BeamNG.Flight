-- beamngFlightDev_recorder (development only, never released; #120): a flight recorder for test flights. While on,
-- it writes one CSV row every 1/rate s of game time (paused: nothing; slow motion: rows still every 1/rate s of sim
-- time), one file per recording in <user folder>/beamng_flight_dev/flights/<date>_<time>_<model>[_<label>].csv. A row holds:
--   t_s: game time since the start; our flight state's fields (beamngFlight_core, SI units as in
--   lua/ge/extensions/beamngFlight/fields.lua: m, m/s, degrees); the autopilot's modes; and values from the
--   player's vehicle (throttle, rpm, brakes, fuel, relative air density, air temperature, total mass, plus any extra
--   electrics the test names); last, the stage: a label a test sets with setStage (the test pilot, #123), else empty.
-- The vehicle values live in the vehicle's own Lua VM: each sample asks for them (queueLuaCommand) and the answer
-- comes back a frame later (M.vrow), so a row carries the vehicle values from the previous sample's request, at
-- most one frame plus one sample old.
-- Size: about 400 bytes a row with the airframe columns, so 10 rows/s is about 15 MB an hour. Mass (the nodes' masses summed; fuel burn shows there) every MASS_EVERY
-- samples.
-- Extra electrics: start({ extras = { ... } }), or per plane model in EXTRAS below (used when start gives none).
--   python3 dev/remote.py lua 'return beamngFlightDev_recorder.start({ rate = 10 })'
--   python3 dev/remote.py lua 'return beamngFlightDev_recorder.stop()'
-- Read back by dev/flightlog.py (summary) and the debug server's /flight page (charts).

local M = {}

local DIR = '/beamng_flight_dev/flights/'   -- (lowercase: the game lowercases a folder it creates)
local DEFAULT_RATE = 10        -- rows per second of game time
local MAX_RATE = 60
local FLUSH_S = 1
local MASS_EVERY = 20

-- extra electrics per plane model (jbeam name), recorded after the standard columns
local EXTRAS = {
  ['737_100'] = { 'throttle737', 'thrust737', 'thrustLapse737', 'flap', 'trueAirspeed', 'indicatedAirspeed' },
  aerobatic = { 'rudder_input', 'aileron', 'elevator' },   -- (Strato HMX 920: its rudder reads rudder_input, #4)
}

-- our flight state's fields, in this order (fields.lua; a field the state lacks is left empty)
local FIELDS = { 'alt', 'agl', 'ra', 'ias', 'tas', 'gs', 'vs', 'pitch', 'roll', 'heading', 'track', 'aoa', 'slip', 'g',
  'lat', 'lon' }
local UNITS = { alt = 'm', agl = 'm', ra = 'm', ias = 'mps', tas = 'mps', gs = 'mps', vs = 'mps', pitch = 'deg',
  roll = 'deg', heading = 'deg', track = 'deg', aoa = 'deg', slip = 'deg', g = 'g', lat = 'deg', lon = 'deg' }
-- the autopilot's modes and its bugs (SI: m/s, m, deg; the targets a step test is measured against, #123)
local AP = { 'engaged', 'lat', 'vert', 'at', 'spd', 'alt', 'hdg', 'vs' }
-- the vehicle's standard values: column name and the vehicle Lua that reads it
local VEH = {
  { 'throttle', 'electrics.values.throttle' },
  { 'rpm', 'electrics.values.rpm' },
  { 'brake', 'electrics.values.brake' },
  { 'parkingbrake', 'electrics.values.parkingbrake' },
  { 'fuel', 'electrics.values.fuel' },
  { 'density_rel', 'obj:getRelativeAirDensity()' },
  { 'temp_K', 'obj:getEnvTemperature()' },
  -- the airframe (for later work, #115): the controls as the plane's electrics have them (pitch / roll / yaw, the
  -- usual names; empty where a plane uses others: add those as extras), the game's acceleration sensor (vehicle
  -- sensors.gx / gy / gz, m/s^2, in the vehicle's own axes, gravity included: gz about -9.8 parked), the rotation
  -- rates (rad/s, obj:getPitch/Roll/YawAngularVelocity) and the damage so far (beamstate.damage: energy the
  -- structure has absorbed, J; it jumps when something bends or comes off)
  { 'ctl_pitch', 'electrics.values.pitch' },
  { 'ctl_roll', 'electrics.values.roll' },
  { 'ctl_yaw', 'electrics.values.yaw' },
  { 'sensor_gx', 'sensors.gx' },
  { 'sensor_gy', 'sensors.gy' },
  { 'sensor_gz', 'sensors.gz' },
  { 'rate_pitch', 'obj:getPitchAngularVelocity()' },
  { 'rate_roll', 'obj:getRollAngularVelocity()' },
  { 'rate_yaw', 'obj:getYawAngularVelocity()' },
  { 'damage_J', 'beamstate.damage' },
}

local rec = nil   -- while recording: { file, path, name, rate, extras, t, acc, rows, flushIn, n, veh = {}, mass }

local function out(level, msg) log(level, 'beamngFlightDev', msg) end

local function cell(v)
  if v == nil then return '' end
  if type(v) == 'number' then
    if v ~= v then return '' end
    if v == math.floor(v) and math.abs(v) < 1e9 then return string.format('%d', v) end
    return string.format('%.5g', v)
  end
  if type(v) == 'boolean' then return v and '1' or '0' end
  return (tostring(v):gsub('[,\r\n]', ' '))
end

-- the vehicle Lua that sends one sample's values back to M.vrow
local function vehicleQuery(extras, withMass)
  local parts = {}
  for _, c in ipairs(VEH) do parts[#parts + 1] = string.format('[%q] = %s', c[1], c[2]) end
  for _, e in ipairs(extras) do parts[#parts + 1] = string.format('[%q] = electrics.values[%q]', e, e) end
  local mass = withMass and [[
local m = 0
for _, n in pairs(v.data.nodes) do m = m + obj:getNodeMass(n.cid) end
r.mass_kg = m]] or ''
  return string.format([[
local ok, err = pcall(function()
local r = { %s }
%s
obj:queueGameEngineLua(string.format('if beamngFlightDev_recorder then beamngFlightDev_recorder.vrow(%%q) end', jsonEncode(r)))
end)
if not ok then obj:queueGameEngineLua(string.format('log("E", "beamngFlightDev", %%q)', 'recorder: vehicle query: ' .. tostring(err))) end]],
    table.concat(parts, ', '), mass)
end

function M.vrow(s)
  if not rec then return end
  local ok, t = pcall(jsonDecode, s)
  if ok and type(t) == 'table' then
    for k, v in pairs(t) do rec.veh[k] = v end
  end
end

local function header(extras)
  local h = { 't_s' }
  for _, f in ipairs(FIELDS) do h[#h + 1] = f .. '_' .. UNITS[f] end
  for _, a in ipairs(AP) do h[#h + 1] = 'ap_' .. a end
  for _, c in ipairs(VEH) do h[#h + 1] = c[1] end
  h[#h + 1] = 'mass_kg'
  for _, e in ipairs(extras) do h[#h + 1] = 'x_' .. e end
  h[#h + 1] = 'stage'
  return table.concat(h, ',')
end

local function sample()
  local veh = getPlayerVehicle(0)
  if veh then veh:queueLuaCommand(vehicleQuery(rec.extras, rec.n % MASS_EVERY == 0)) end
  rec.n = rec.n + 1
  local core = rawget(_G, 'beamngFlight_core')
  local st = core and core.getState and core.getState()
  local f = st and st.fields or {}
  local ap = st and st.ap or {}
  local row = { cell(rec.t) }
  for _, k in ipairs(FIELDS) do row[#row + 1] = cell(f[k]) end
  for _, k in ipairs(AP) do row[#row + 1] = cell(ap[k]) end
  for _, c in ipairs(VEH) do row[#row + 1] = cell(rec.veh[c[1]]) end
  row[#row + 1] = cell(rec.veh.mass_kg)
  for _, e in ipairs(rec.extras) do row[#row + 1] = cell(rec.veh[e]) end
  row[#row + 1] = cell(rec.stage)
  rec.file:write(table.concat(row, ','), '\n')
  rec.rows = rec.rows + 1
end

-- start({ rate = rows per second of game time, extras = { electrics names }, label = 'climb test' }); returns the
-- file's path or why not
function M.start(opts)
  opts = type(opts) == 'table' and opts or {}
  if rec then M.stop() end
  local veh = getPlayerVehicle(0)
  local model = veh and veh:getJBeamFilename() or 'none'
  local rate = math.max(0.1, math.min(MAX_RATE, tonumber(opts.rate) or DEFAULT_RATE))
  local extras = type(opts.extras) == 'table' and opts.extras or EXTRAS[model] or {}
  if not FS:directoryExists(DIR) then FS:directoryCreate(DIR, true) end
  local label = tostring(opts.label or ''):gsub('[^%w_%-]+', '-'):gsub('^%-+', ''):gsub('%-+$', ''):sub(1, 40)
  local name = os.date('%Y-%m-%d_%H-%M-%S') .. '_' .. model:gsub('[^%w_%-]', '_') .. (label ~= '' and ('_' .. label) or '')
    .. '.csv'
  name = name:lower()   -- (the game lowercases a file name it creates: keep ours the same, or the page can't match it)
  local file = io.open(DIR .. name, 'w')
  if not file then out('E', 'recorder: cannot write ' .. DIR .. name); return 'cannot write ' .. DIR .. name end
  file:write(header(extras), '\n')
  rec = { file = file, name = name, path = DIR .. name, rate = rate, extras = extras, t = 0, acc = 0, rows = 0,
    flushIn = FLUSH_S, n = 0, veh = {}, model = model }
  if veh then veh:queueLuaCommand(vehicleQuery(extras, true)) end   -- (the first row's vehicle values)
  out('I', string.format('recorder: recording %s at %g rows/s', name, rate))
  return rec.path
end

function M.stop()
  if not rec then return 'not recording' end
  rec.file:close()
  local msg = string.format('recorder: stopped %s, %d rows, %.0f s of game time', rec.name, rec.rows, rec.t)
  out('I', msg)
  rec = nil
  return msg
end

-- { on, name, rate, rows, t } for Mod Dev Tools and the /flight page
function M.status()
  if not rec then return { on = false } end
  return { on = true, name = rec.name, rate = rec.rate, rows = rec.rows, t = rec.t, model = rec.model }
end

function M.dir() return DIR end

-- the stage column's label from now on (nil: empty)
function M.setStage(name) if rec then rec.stage = name end end

-- the vehicle's values from the last sample (VEH's columns and the extras; {} while not recording)
function M.latest() return rec and rec.veh or {} end

function M.onUpdate(dtReal, dtSim)
  if not rec then return end
  local ok, err = pcall(function()
    dtSim = dtSim or 0
    if dtSim > 0 then
      rec.t = rec.t + dtSim
      rec.acc = rec.acc + dtSim
      local period = 1 / rec.rate
      if rec.acc >= period then
        rec.acc = rec.acc % period   -- (one row per frame at most: a long frame doesn't write a burst)
        sample()
      end
    end
    rec.flushIn = rec.flushIn - (dtReal or 0)
    if rec.flushIn <= 0 then rec.flushIn = FLUSH_S; rec.file:flush() end
  end)
  if not ok then
    out('E', 'recorder: ' .. tostring(err) .. ' (stopped)')
    pcall(function() rec.file:close() end)
    rec = nil
  end
end

function M.onExtensionUnloaded()
  if rec then M.stop() end
end

return M
