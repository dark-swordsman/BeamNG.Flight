-- The MFD map's base map (#32): topographic or satellite tiles from BeamNG.Earth's world map. BeamNG.Earth's server
-- writes them as files into the game's temp folder on request (the game's UI browser can't fetch http, not even from
-- 127.0.0.1: docs/QUIRKS.md); the UI draws them from those files.
--
-- INTERNAL: there is no API call for map tiles yet (asked upstream, #32), so this uses BeamNG.Earth's own
-- beamngEarth_settings.mapTiles(list) and mapTilePath(layer, z, x, y) (lua/ge/extensions/beamngEarth/settings.lua),
-- checked before every use. Tiles are slippy-map (web mercator) z / x / y; layers 'map' (terrain light: hillshade,
-- water, roads) and 'sat' (imagery). A 'sat' tile can come back as its stand-in ('satp': a lesser source shown until
-- the real one is built), which is still asked for.
-- Its mapTiles keeps one list for the server: whoever asks last wins, so our map and BeamNG.Earth's own world map
-- (pause menu) or in-vehicle map, open at the same time, take turns cancelling each other's tiles.
-- LATER: move to the API call once BeamNG.Earth has one.

local M = {}

local LAYERS = { map = true, sat = true }
local MAX_ASK = 128   -- tiles a request at most (BeamNG.Earth's server: maptiles.MAX_FILES_REQUEST)

local function earth()
  local s = rawget(_G, 'beamngEarth_settings')
  if not (s and type(s.mapTiles) == 'function' and type(s.mapTilePath) == 'function') then return nil end
  return s
end

-- whether tiles can be had at all, and why not
function M.status()
  if not rawget(_G, 'beamngEarth_api') then return false, 'BeamNG.Earth not loaded' end
  if not earth() then return false, "BeamNG.Earth's map tiles not found (its version changed?)" end
  return true
end

-- list: { {z, x, y, layer}, ... } the map wants and doesn't have, the most wanted first. Asks BeamNG.Earth for them
-- and answers which are there: { tiles = { { key = 'layer/z/x/y', path = vfs path, prov = true for a stand-in } } }
-- or { error = reason }.
function M.ask(list)
  local ok, why = M.status()
  if not ok then return { error = why } end
  local s = earth()
  local clean = {}
  for _, t in ipairs(type(list) == 'table' and list or {}) do
    local z, x, y, layer = tonumber(t[1]), tonumber(t[2]), tonumber(t[3]), t[4]
    if z and x and y and LAYERS[layer] then clean[#clean + 1] = { z, x, y, layer } end
    if #clean >= MAX_ASK then break end
  end
  local out = {}
  for _, key in ipairs(s.mapTiles(clean) or {}) do
    local layer, z, x, y = tostring(key):match('^(%a+)/(%d+)/(%d+)/(%d+)$')
    if layer then
      local prov = layer == 'satp'
      out[#out + 1] = { key = (prov and 'sat' or layer) .. '/' .. z .. '/' .. x .. '/' .. y,
        path = s.mapTilePath(layer, tonumber(z), tonumber(x), tonumber(y)), prov = prov or nil }
    end
  end
  return { tiles = out }
end

return M
