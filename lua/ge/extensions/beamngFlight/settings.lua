-- The user's settings (the MFD's SYS page, docs/SETTINGS.md), kept in one JSON file like a real unit keeps its setup
-- through a power cycle. Only what the user changed is stored; each default stays where docs/SETTINGS.md says (most in
-- the UI's SETTINGS object). This store doesn't know the settings: the UI checks keys and values when it applies them,
-- Lua reads the few it needs (core.lua).

local M = {}

local FILE = '/settings/beamngFlight/settings.json'

local log = function() end
local values = {}

function M.init(logFn)
  log = logFn or log
  local ok, t = pcall(jsonReadFile, FILE)
  values = {}
  if ok and type(t) == 'table' then
    for k, v in pairs(t) do if type(k) == 'string' then values[k] = v end end
  end
end

function M.get() return values end

-- set key to value (a string, number or boolean); nil puts it back to its default
function M.set(key, value)
  key = tostring(key or '')
  if not key:match('^[%w_]+$') then return 'bad setting name ' .. key end
  local t = type(value)
  if value ~= nil and t ~= 'string' and t ~= 'number' and t ~= 'boolean' then return 'bad value for ' .. key end
  values[key] = value
  local ok, err = pcall(jsonWriteFile, FILE, values)
  if not ok then log('E', 'settings: saving ' .. FILE .. ' failed: ' .. tostring(err)); return 'saving failed' end
  log('I', 'settings: ' .. key .. ' = ' .. tostring(value))
end

return M
