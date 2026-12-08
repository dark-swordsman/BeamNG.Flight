-- The UI app layouts for flying on BeamNG.Earth (#74, #84), so a new player sees the instruments without adding the
-- app by hand, and gets a screen for flying rather than BeamNG.Earth's driving one (car apps: tacho, drag race,
-- powertrain).
--   First start (no "BeamNG.Flight" layout file yet): make a fresh one, the base apps (ours, the game's messages and
--   input hints) plus the ticked suggestions (BeamNG.Earth's credits, connection and status bar), and make it the
--   layout BeamNG.Earth gets: the game's type map ('beamngEarth' -> our file), and at once if the player is on
--   BeamNG.Earth now. The UI's Getting Started panel (shared/welcome.vue) then explains, and offers more:
--   - fresh(picks): another fresh layout with the suggestions the player ticked;
--   - copy(file): a copy of any layout the player has, plus our app (they trim its car apps themselves);
--   - use(file): which layout BeamNG.Earth uses;
--   - back: the layout BeamNG.Earth used before ours (kept as BEFORE_KEY in settings.json at the first start; for a
--     player who had our layout already, BeamNG.Earth's own), for a player who'd rather not have ours.
--   Every layout made is a new file ("BeamNG.Flight", "BeamNG.Flight 2", ...): a layout the player has is never
--   changed or overwritten. Once the first file exists, nothing is chosen for the player again (switching to another
--   layout in the game's UI Apps sticks).
-- No BeamNG.Earth layout (BeamNG.Earth not installed): nothing happens, and the panel says so.
-- Through the game's layout module, ui_appLayouts (lua/ge/extensions/ui/appLayouts.lua: getAvailableLayouts,
-- createLayout, getLayoutForType, setLayoutForType); BeamNG.Earth asks for its layout by that type (beamngEarth/core.lua
-- M.APP_LAYOUT, setGameState('freeroam', 'beamngEarth', ...)), and core_gamestate.requestGameState sends it again.
-- LATER: a fresh layout doesn't follow later changes to BeamNG.Earth's own apps (a new app in a BeamNG.Earth update).

local M = {}

local EARTH_TYPE = 'beamngEarth'
local TITLE = 'BeamNG.Flight'
local FILE = '/settings/ui_apps/layouts/beamng_flight.uilayout.json'   -- what createLayout names TITLE (first one)
local APP = 'beamngFlight'                                             -- app.json appName
-- always in a fresh layout: ours, and the game's messages (topLeftApps hosts the Messages app: without it no game
-- message shows, ours included) and input hints
local BASE = { APP, 'topLeftApps', 'inputHints' }
-- offered as ticks in the Getting Started panel (on: ticked at first); only those whose app is installed
local SUGGESTIONS = {
  { app = 'beamngEarthCredits', dir = 'BeamNGEarthCredits', name = 'BeamNG.Earth credits', on = true,
    why = 'the map data\'s sources: their licences ask for visible credit' },
  { app = 'beamngEarthBanner', dir = 'BeamNGEarthBanner', name = 'BeamNG.Earth connection', on = true,
    why = 'what is wrong with the world server (hidden while all is well)' },
  { app = 'beamngEarthStatus', dir = 'BeamNGEarthStatus', name = 'BeamNG.Earth status bar', on = true,
    why = 'street, town and country, and the world loading' },
  { app = 'beamngEarthAltitude', dir = 'BeamNGEarthAltitude', name = 'BeamNG.Earth altitude', on = false,
    why = 'height above sea and ground (the PFD shows them too)' },
}
local TRY_S = 2          -- ask again this often while the game's layout module isn't loaded
local MAX_TRIES = 150    -- then give up (5 minutes), logged
local MSG_S = 10

local BEFORE_KEY = 'layoutBefore'   -- settings.json: the file BeamNG.Earth used before the first start switched

local log = function() end
local store = nil                    -- the settings store (beamngFlight/settings.lua: get, set), from init
local status = { state = 'inactive', reason = 'not tried yet' }
local tryIn, tries = 0, 0
local done = false

local function finish(state, reason)
  done = true
  status = { state = state, reason = reason }
  log(state == 'error' and 'E' or 'I', 'layout: ' .. reason)
end

local function api()
  local L = ui_appLayouts
  if L and L.getAvailableLayouts and L.createLayout and L.setLayoutForType and L.getLayoutForType then return L end
end

local function installed(s) return FS:fileExists('/ui/modules/apps/' .. s.dir .. '/app.json') end

-- the layout the player gets on BeamNG.Earth: their choice for the type, else the type's own file, else any of it
local function earthLayout(L, all)
  local chosen = L.getLayoutForType(EARTH_TYPE)
  local first, own = nil, nil
  for _, l in ipairs(all or L.getAvailableLayouts()) do
    if l.type == EARTH_TYPE then
      if l.filename == chosen then return l end
      first = first or l
      -- (lower: the game lowercases the names of the files it writes, so the player's copy is beamngearth.*)
      if l.filename and l.filename:lower():match('/' .. EARTH_TYPE:lower() .. '%.uilayout%.json$') then own = l end
    end
  end
  return own or first
end

-- the layout to go back to: the one kept at the first start while it still exists, else the type's own (BeamNG.Earth's
-- layout, the player's copy of it or the stock one); nil if neither
local function beforeLayout(all)
  local kept = store and store.get()[BEFORE_KEY]
  local own
  for _, l in ipairs(all) do
    if l.type == EARTH_TYPE and l.filename then
      if l.filename == kept then return l end
      if l.filename:lower():match('/' .. EARTH_TYPE:lower() .. '%.uilayout%.json$') then own = l end
    end
  end
  return own
end

local function hasApp(layout, name)
  for _, a in ipairs(layout and layout.apps or {}) do if a.appName == name then return a end end
end

-- Make it the layout BeamNG.Earth uses; on BeamNG.Earth now: have the game send its state again. The UI takes its
-- layout from that event (GameStateUpdate -> appLayoutsStore useLayout('beamngEarth')), which the type map now turns
-- into ours; setting the layout module's current layout alone didn't change the screen (2026-12-06). Returns whether
-- the screen changed now.
local function use(L, file)
  if not L.setLayoutForType(EARTH_TYPE, file) then error('setLayoutForType refused ' .. tostring(file)) end
  local gs = core_gamestate and core_gamestate.getGameState and core_gamestate.getGameState()
  local now = gs and gs.appLayout == EARTH_TYPE and core_gamestate.requestGameState ~= nil
  if now then core_gamestate.requestGameState() end
  return now
end

-- base, or "base 2", "base 3", ...: the first title no layout has (the game's layout menu shows titles; the file names
-- follow, createLayout makes them from the title). Bounded: 99 tries, then base with the game's own file suffix.
local function freeTitle(L, base)
  local taken = {}
  for _, l in ipairs(L.getAvailableLayouts()) do if l.title then taken[tostring(l.title)] = true end end
  if not taken[base] then return base end
  for i = 2, 99 do
    local t = base .. ' ' .. i
    if not taken[t] then return t end
  end
  log('W', 'layout: no free title for ' .. base .. ' up to 99')
  return base
end

-- a fresh layout: BASE plus the suggestions in picks (a set of app names), placed where the player's BeamNG.Earth
-- layout has them (else the app's own default place); returns its file
local function makeFresh(L, picks)
  local src = earthLayout(L)
  if not src then error('no BeamNG.Earth layout (type ' .. EARTH_TYPE .. ')') end
  local apps = {}
  local function add(name)
    local a = hasApp(src, name)
    apps[#apps + 1] = { appName = name, placement = a and a.placement and deepcopy(a.placement) or nil }
  end
  for _, name in ipairs(BASE) do add(name) end
  for _, s in ipairs(SUGGESTIONS) do if picks[s.app] and installed(s) then add(s.app) end end
  local file = L.createLayout({ title = freeTitle(L, TITLE), type = EARTH_TYPE, apps = apps })
  if not file then error('createLayout failed') end
  return file
end

-- A copy of the layout in file, with our app added (type BeamNG.Earth's, so it's offered there and choosing it in the
-- game's menu doesn't change another type's layout); returns its file
local function makeCopy(L, file)
  local src
  for _, l in ipairs(L.getAvailableLayouts()) do if l.filename == file then src = l end end
  if not src then error('no layout ' .. tostring(file)) end
  local apps = deepcopy(src.apps or {})
  if not hasApp(src, APP) then apps[#apps + 1] = { appName = APP } end
  local out = L.createLayout({ title = freeTitle(L, TITLE .. ' (' .. tostring(src.title or src.type or 'layout') .. ')'),
    type = EARTH_TYPE, apps = apps })
  if not out then error('createLayout failed') end
  return out
end

local function firstStart(L)
  if FS:fileExists(FILE) then return finish('ok', FILE .. ' exists (left as the player has it)') end
  if not earthLayout(L) then return finish('inactive', 'no BeamNG.Earth layout (type ' .. EARTH_TYPE .. '): nothing made') end
  local before = earthLayout(L)
  if store then store.set(BEFORE_KEY, before.filename) end   -- (for "switch back", before ours takes its place)
  local picks = {}
  for _, s in ipairs(SUGGESTIONS) do picks[s.app] = s.on end
  local file = makeFresh(L, picks)
  if file ~= FILE then
    -- (another name: the game's file naming changed; it's made, but the next start would make another)
    return finish('error', 'createLayout made ' .. tostring(file) .. ', expected ' .. FILE)
  end
  local now = use(L, file)
  finish('ok', 'made ' .. file .. (now and ', in use now' or ', used from the next BeamNG.Earth start'))
  if ui_message then
    ui_message('BeamNG.Flight: new UI layout "' .. TITLE .. '" for flying' ..
      (now and ', now in use.' or ', used on BeamNG.Earth.') .. ' The Getting Started panel has the choices.',
      MSG_S, 'beamngFlightLayout')
  end
end

function M.init(logFn, settingsStore) log = logFn or log; store = settingsStore end

function M.update(dt)
  if done then return end
  tryIn = tryIn - dt
  if tryIn > 0 then return end
  tryIn = TRY_S
  tries = tries + 1
  local L = api()
  if not L then
    status = { state = 'inactive', reason = 'the game\'s layout module (ui_appLayouts) isn\'t loaded' }
    if tries >= MAX_TRIES then finish('error', 'gave up: ui_appLayouts never loaded (or lacks a function we use)') end
    return
  end
  local ok, err = pcall(firstStart, L)
  if not ok then finish('error', 'setting up failed: ' .. tostring(err)) end   -- (once: not tried again this session)
end

function M.status() return status end

-- What the Getting Started panel shows: { used = the file BeamNG.Earth gets, layouts = every layout (BeamNG.Earth's
-- first; flight = has our app), suggestions, inactive = why there are no choices }
function M.list()
  local L = api()
  if not L then return { inactive = 'the game\'s layout module isn\'t loaded' } end
  local all = L.getAvailableLayouts()
  local used = earthLayout(L, all)
  if not used then return { inactive = 'BeamNG.Earth isn\'t installed: the layouts are made for it' } end
  local layouts = {}
  for _, l in ipairs(all) do
    if l.filename and not l.devonly then
      layouts[#layouts + 1] = { file = l.filename, title = tostring(l.title or l.filename), type = tostring(l.type or ''),
        earth = l.type == EARTH_TYPE, flight = hasApp(l, APP) ~= nil }
    end
  end
  -- (bounded: one sort of a list the size of the player's layouts)
  table.sort(layouts, function(a, b)
    if a.earth ~= b.earth then return a.earth end
    if a.flight ~= b.flight then return a.flight end
    return a.title:lower() < b.title:lower()
  end)
  local sugg = {}
  for _, s in ipairs(SUGGESTIONS) do
    if installed(s) then sugg[#sugg + 1] = { app = s.app, name = s.name, why = s.why, on = s.on } end
  end
  local before = beforeLayout(all)
  return { used = used.filename, layouts = layouts, suggestions = sugg,
    before = before and { file = before.filename, title = tostring(before.title or before.filename) } or nil }
end

-- The panel's buttons: 'fresh' (arg: the ticked suggestions' app names, comma-separated), 'copy' (arg: a layout's
-- file), 'use' (arg: a layout's file). Returns a line for the panel, or raises.
function M.act(cmd, arg)
  local L = api()
  if not L then error('the game\'s layout module isn\'t loaded') end
  local file
  if cmd == 'fresh' then
    local picks = {}
    for name in tostring(arg or ''):gmatch('[^,]+') do picks[name] = true end
    file = makeFresh(L, picks)
  elseif cmd == 'copy' then
    file = makeCopy(L, tostring(arg))
  elseif cmd == 'use' then
    file = tostring(arg)
  elseif cmd == 'back' then
    local b = beforeLayout(L.getAvailableLayouts())
    if not b then error('no layout to go back to') end
    file = b.filename
  else
    error('unknown layout command ' .. tostring(cmd))
  end
  local now = use(L, file)
  log('I', 'layout: ' .. cmd .. ' -> ' .. file .. (now and ' (in use now)' or ''))
  local switched = cmd == 'use' or cmd == 'back'
  return (switched and 'BeamNG.Earth uses ' or 'Made ') .. file:match('([^/]+)%.uilayout%.json$') ..
    (now and (switched and ' now.' or ', in use now.') or (switched and ' from its next start.' or ', used on BeamNG.Earth.'))
end

return M
