-- The "BeamNG.Flight" UI app layout (#74), so a new player sees the instruments without adding the app by hand.
-- Once, while no such layout exists yet: copy the layout the player uses on BeamNG.Earth (layouts of type
-- 'beamngEarth': their own choice for that type if they made one, else BeamNG.Earth's ".Earth"), title the copy
-- "BeamNG.Flight", add our app if it isn't in it, and make it the layout BeamNG.Earth gets: the game's type map
-- ('beamngEarth' -> our file), and at once if the player is on BeamNG.Earth now. A game message says what happened.
-- Once the file exists it's the player's: never changed, and never chosen again (switching back to another layout
-- sticks). No BeamNG.Earth layout (BeamNG.Earth not installed): nothing happens.
-- Through the game's layout module, ui_appLayouts (lua/ge/extensions/ui/appLayouts.lua: getAvailableLayouts,
-- duplicateLayout, addApp, setLayoutForType); BeamNG.Earth asks for its layout by that type (beamngEarth/core.lua
-- M.APP_LAYOUT, setGameState('freeroam', 'beamngEarth', ...)), and core_gamestate.requestGameState sends it again.
-- LATER: the copy doesn't follow later changes to BeamNG.Earth's own layout (new apps in a BeamNG.Earth update).

local M = {}

local EARTH_TYPE = 'beamngEarth'
local TITLE = 'BeamNG.Flight'
local FILE = '/settings/ui_apps/layouts/beamng_flight.uilayout.json'   -- what duplicateLayout names TITLE
local APP = 'beamngFlight'                                             -- app.json appName
local TRY_S = 2          -- ask again this often while the game's layout module isn't loaded
local MAX_TRIES = 150    -- then give up (5 minutes), logged
local MSG_S = 10

local log = function() end
local status = { state = 'inactive', reason = 'not tried yet' }
local tryIn, tries = 0, 0
local done = false

local function finish(state, reason)
  done = true
  status = { state = state, reason = reason }
  log(state == 'error' and 'E' or 'I', 'layout: ' .. reason)
end

-- the layout the player gets on BeamNG.Earth: their choice for the type, else the type's own file, else any of it
local function earthLayout(L)
  local chosen = L.getLayoutForType and L.getLayoutForType(EARTH_TYPE)
  local first, own = nil, nil
  for _, l in ipairs(L.getAvailableLayouts()) do
    if l.type == EARTH_TYPE then
      if l.filename == chosen then return l end
      first = first or l
      -- (lower: the game lowercases the names of the files it writes, so the player's copy is beamngearth.*)
      if l.filename and l.filename:lower():match('/' .. EARTH_TYPE:lower() .. '%.uilayout%.json$') then own = l end
    end
  end
  return own or first
end

local function hasApp(layout)
  for _, a in ipairs(layout.apps or {}) do if a.appName == APP then return true end end
  return false
end

local function setUp(L)
  if FS:fileExists(FILE) then return finish('ok', FILE .. ' exists (left as the player has it)') end
  local src = earthLayout(L)
  if not src then return finish('inactive', 'no BeamNG.Earth layout (type ' .. EARTH_TYPE .. '): nothing to copy') end
  local file = L.duplicateLayout(src.filename, TITLE)
  if file ~= FILE then
    -- (another name: the game's file naming changed; leave it rather than guess)
    return finish('error', 'duplicateLayout made ' .. tostring(file) .. ', expected ' .. FILE)
  end
  if not hasApp(src) and not L.addApp(file, APP) then return finish('error', 'addApp failed for ' .. file) end
  L.setLayoutForType(EARTH_TYPE, file)
  -- On BeamNG.Earth now: have the game send its state again. The UI takes its layout from that event
  -- (GameStateUpdate -> appLayoutsStore useLayout('beamngEarth')), which the type map now turns into ours; setting the
  -- layout module's current layout alone didn't change the screen (2026-12-06).
  local gs = core_gamestate and core_gamestate.getGameState and core_gamestate.getGameState()
  local now = gs and gs.appLayout == EARTH_TYPE and core_gamestate.requestGameState ~= nil
  if now then core_gamestate.requestGameState() end
  finish('ok', 'made ' .. file .. ' from ' .. tostring(src.filename) .. (now and ', in use now' or ', used from the next BeamNG.Earth start'))
  if ui_message then
    ui_message('BeamNG.Flight: new UI layout "' .. TITLE .. '" (your BeamNG.Earth layout plus the flight instruments)' ..
      (now and ', now in use.' or ', used on BeamNG.Earth.') .. ' Switch layouts in UI Apps; Alt+0 hides the instruments.',
      MSG_S, 'beamngFlightLayout')
  end
end

function M.init(logFn) log = logFn or log end

function M.update(dt)
  if done then return end
  tryIn = tryIn - dt
  if tryIn > 0 then return end
  tryIn = TRY_S
  tries = tries + 1
  local L = ui_appLayouts
  if not (L and L.getAvailableLayouts and L.duplicateLayout and L.addApp and L.setLayoutForType) then
    status = { state = 'inactive', reason = 'the game\'s layout module (ui_appLayouts) isn\'t loaded' }
    if tries >= MAX_TRIES then finish('error', 'gave up: ui_appLayouts never loaded (or lacks a function we use)') end
    return
  end
  local ok, err = pcall(setUp, L)
  if not ok then finish('error', 'setting up failed: ' .. tostring(err)) end   -- (once: not tried again this session)
end

function M.status() return status end

return M
