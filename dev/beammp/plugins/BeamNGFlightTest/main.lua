-- A test plugin for the local BeamMP server (#146; development only, never shipped): it shows what a server plugin
-- sees and lets a client measure the event path (docs/feature-specs/beammp-research.md, open question 1).
--   - logs players joining and leaving, with the identity BeamMP's backend vouched for;
--   - echoes the client event "bngfPing" back to its sender as "bngfPong" (same data), and logs its size, so a
--     client can time round trips and try sizes and rates;
--   - every 5 s, logs each player's vehicles and their raw positions (what BeamMP syncs).
-- dev/beammp.sh mounts this folder into the server's Resources/Server; the server reloads it when a file changes.

local TAG = '[BeamNGFlightTest] '
local pings, pingBytes = 0, 0

local function log(s) print(TAG .. s) end

function BNGFT_onAuth(name, role, isGuest, identifiers)
  local ids = {}
  for k, v in pairs(identifiers or {}) do ids[#ids + 1] = k .. '=' .. tostring(v) end
  log(('auth: %s role=%s guest=%s ids={%s}'):format(name, tostring(role), tostring(isGuest), table.concat(ids, ' ')))
end

function BNGFT_onJoin(pid) log(('join: %d %s'):format(pid, MP.GetPlayerName(pid))) end
function BNGFT_onLeave(pid) log(('leave: %d'):format(pid)) end

-- Client events arrive as (sender id, data string).
function BNGFT_onPing(pid, data)
  pings, pingBytes = pings + 1, pingBytes + #data
  MP.TriggerClientEvent(pid, 'bngfPong', data)
end

function BNGFT_tick()
  if pings > 0 then
    log(('pings: %d, %d bytes in the last 5 s'):format(pings, pingBytes))
    pings, pingBytes = 0, 0
  end
  for pid, name in pairs(MP.GetPlayers() or {}) do
    for vid in pairs(MP.GetPlayerVehicles(pid) or {}) do
      local pos, err = MP.GetPositionRaw(pid, vid)
      if err and err ~= '' then
        log(('%s vehicle %d: %s'):format(name, vid, err))
      else
        local p = pos.pos or {}
        log(('%s vehicle %d: pos %.1f %.1f %.1f'):format(name, vid, p[1] or 0, p[2] or 0, p[3] or 0))
      end
    end
  end
end

MP.RegisterEvent('onPlayerAuth', 'BNGFT_onAuth')
MP.RegisterEvent('onPlayerJoin', 'BNGFT_onJoin')
MP.RegisterEvent('onPlayerDisconnect', 'BNGFT_onLeave')
MP.RegisterEvent('bngfPing', 'BNGFT_onPing')
MP.RegisterEvent('BNGFT_tick', 'BNGFT_tick')
MP.CreateEventTimer('BNGFT_tick', 5000)
log('loaded on server ' .. table.concat({ MP.GetServerVersion() }, '.'))
