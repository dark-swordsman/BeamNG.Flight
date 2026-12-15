# BeamMP: how it works, and what we could run on its servers

Research for #146: whether BeamMP (BeamNG.drive's most used multiplayer mod) can carry our multiplayer parts: radio
voice by COM frequency (`radio.md`, Decided 5), ATC (#49), other players as traffic (#34), shared state. Not a spec:
what we found, what's still open, and what it implies. Each piece of work becomes an issue. Sources:
`docs/references/beammp.md`.

Status (2026-12-13): server running locally with dark's AuthKey and a test plugin (`dev/beammp.sh`, docs/TESTING.md
"BeamMP server"); no client has joined yet. Read from source: server v3.9.3, the client mod at its 2026-12-03 commit,
BeamNG.Earth's BeamMP support (its `beammp/` folder, 1.11.x).

## The parts

- **Server**: one official binary (BeamMP/BeamMP-Server; Linux builds for Debian / Ubuntu, a Windows exe). Port 30814,
  TCP + UDP. Config `ServerConfig.toml` (name, map, `MaxCars`, `MaxPlayers`, `Private`, `AuthKey`), files under
  `Resources/`: `Client/` holds mod zips sent to every player who joins, `Server/<plugin>/` holds Lua plugins.
- **Launcher**: a program on each player's computer that logs in, downloads the server's mods into
  `<user folder>/mods/multiplayer/` and relays between the game and the server. The game reaches it over TCP on
  127.0.0.1 (ports 4444 and 4445 by default; client mod `MPCoreNetwork.lua`, `MPGameNetwork.lua`).
- **Client mod** (BeamMP/BeamMP, `multiplayerbeammp`): game Lua that syncs vehicles (spawns, edits, positions,
  inputs, broken parts) and gives mods an event API.
- **Backend** (BeamMP's servers): accounts, the server list, and checking each player who joins.

## Hosting: how people run servers

No official container image. Three common routes, all running the same official binary:

1. **Rented game hosting**: most hosts use a game-server panel (Pterodactyl / Pelican), each server a Docker container
   set up by a script that downloads the binary. Owners can upload to `Resources/` and edit the config; little else.
2. **Community Docker images** (several, all wrapping the binary; BeamNG.Earth publishes its own with its plugin).
3. **The bare binary** on a Linux VPS (often under systemd) or the Windows exe at home.

So anything of ours on the server must be a plugin in `Resources/Server` and mod zips in `Resources/Client`: no
extra programs, ports or files outside `Resources/`, which panel hosts often don't allow.

## Findings

- (2026-12-13) **An AuthKey is required, even for a private server.** The server exits without one (`TConfig.cpp`),
  and each joining player's key is checked against the backend with it (`TNetwork.cpp`, `/pkToUser`). A local test
  server needs a BeamMP account (keymaster.beammp.com) and internet. `Private = true` only keeps it off the list.
  What the key does: it's the server's id in its heartbeat to the backend (`THeartbeatThread.cpp`, sent as `uuid`;
  the backend can refuse it, with a reason), which lists a public server; and it vouches for the server when a joining
  player's session key is checked: the backend answers with the player's username, roles, guest flag and account
  identifiers, or the player is kicked. Why (our reading; BeamMP doesn't say): names can't be faked, so plugins can
  trust a player's id (permissions, per-player data, a future ATC role); BeamMP can ban players everywhere and revoke
  a server's key; every listed server belongs to an account. The key is a secret: whoever has it runs servers as
  that account.
- (2026-12-13) **Server plugins** are Lua 5.3, built into the binary, each a folder in `Resources/Server/` with its own
  Lua state and the full standard library (`luaL_openlibs`: `io` and `os` too, so a plugin can run programs, as
  BeamNG.Earth runs `curl`). API: `MP.*` (players, vehicles, `GetPositionRaw`, chat, notifications, timers,
  `RegisterEvent`, `TriggerClientEvent[Json]`, `TriggerLocalEvent` / `TriggerGlobalEvent` between plugins, `Settings`),
  `FS.*` (files), `Util.*` (JSON, random, logging), `MP.HTTP.CreateConnection(host, port)` (an HTTP client). No
  socket API. Built-in events: `onInit`, `onPlayerAuth`, `onPlayerConnecting`, `onPlayerJoining`, `onPlayerJoin`,
  `onPlayerDisconnect`, `onChatMessage`, `onVehicleSpawn` / `Edited` / `Reset` / `Deleted` / `PaintChanged`,
  `onConsoleInput`, `onFileChanged`, `onShutdown`.
- (2026-12-13) **Mod ↔ server messages are text events over TCP.** Client: `TriggerServerEvent(name, data)` (strings),
  `AddEventHandler(name, fn)` (`MPGameNetwork.lua`). On the wire `E:<name>:<data>` (the data may hold `:`); events
  arriving over UDP are dropped (`TServer.cpp`). A client can't fire the built-in event names. Packets up to 100 MB
  once authenticated, compressed when over ~1 KB (`TNetwork.cpp`). Binary data must be made text: BeamNG.Earth uses
  base64 with `-` in place of `Z`, because the launcher aborts on a message from the game over 500 bytes containing
  `Zp` (its notes, citing the launcher's `ServerSend`).
- (2026-12-13) **Joining turns other mods off.** On joining, the client mod deactivates every active mod that the
  server doesn't send and that isn't BeamMP's own (`MPModManager.lua`: `checkMod`, its whitelist is
  `multiplayerbeammp`, `beammp`, `translations`), unpacked mods included. So our mod only runs in multiplayer when
  the server sends it as `Resources/Client/<name>.zip`. Untested: whether a server zip named `beamng_flight` keeps a
  dev's unpacked `beamng_flight` active (`getModNameFromPath` strips `unpacked/`, so the names match), and whether
  the dev-only mod is always turned off.
- (2026-12-13) **BeamNG.Earth already runs on BeamMP** (in testing since 1.6.0-beta): a server zip with
  `Resources/Client/beamng_earth.zip` and a plugin (`Resources/Server/BeamNGEarth/main.lua`). Every player still
  needs BeamNG.Earth's app (it builds the world on each computer). Its plugin and client (`mpsession.lua`) handle
  what matters to us:
  - **Positions across rebases**: BeamMP sends each car in its driver's own coordinates; each client tells the
    plugin its anchor (`bngePose`, every 2 s and on a rebase), the plugin sends everyone's anchors (`bngeAnchors`),
    and each client converts other cars into its own frame (`mpanchor.lua`). Players far apart each build their own
    world.
  - **Shared time and weather** from the plugin's settings.
  - **Bulk data over events works**: shared road data as base64 chunks of 24 KB, paced at 1 MB/s for all players.
  - A **"BeamNG.Earth" tab** in BeamMP's server browser; such servers stay off BeamMP's own list.
  - BeamMP's files are never changed: only its events, its functions and a wrap of one of its handlers.

- (2026-12-13) **Plugins reload on save**: the server watches `Resources/Server` and reloads a plugin when one of its
  files changes (`PluginMonitor`); a Lua error shows as `[LUA ERROR]` in the log and the server keeps running.
- (2026-12-13) **In a container the server needs an init process** (`podman run --init`): as the container's first
  process it never got SIGTERM, so `podman stop` waited and killed it.
- (2026-12-13) **No Linux launcher download**: BeamMP's docs have Linux players build it (vcpkg, CMake); v2.8.1
  builds cleanly in a Debian 13 container (`dev/beammp/launcher.Containerfile`). On Linux it finds the game through
  Steam's `libraryfolders.vdf`, assumes the default user folder unless given `--user-path` (the version folder,
  `.../current`), writes BeamMP's mod and the server's mods into `mods/multiplayer/`, keeps its login and cache in
  its own folder, and can't update itself. Its `--user-path` works on Windows only: the Linux `GetGamePath` always
  uses `~/.local/share/BeamNG/BeamNG.drive/current/` (our first test wrote BeamMP's mod into dark's normal folder;
  moved out). `dev/beammp.sh play` mounts the test folder over it for the launcher and game only (bubblewrap). BeamNG.Earth builds it the same way for its players, from BeamMP's newest
  master commit that passed its Linux build, since a release build was once too old for BeamMP's current mod
  ("Invalid lua communication"; its `bmplaunch.py`).
- (2026-12-13) **The game's `-userpath` names the folder holding `current`** (the game adds it; BeamNG.Earth's
  `gameinstall.py`), so a separate user folder for multiplayer is one argument; the launcher passes arguments after
  `--` to the game.
- (2026-12-13) **First event timings, one client on this machine** (game -> launcher -> server -> launcher -> game,
  no real network; the game at about 60 fps): every message came back. Small round trip 15-17 ms; 1 / 10 / 100 /
  500 KB back in 17 / 50 / 17 / 68 ms; a 10 s stream at 50/s of 216 bytes: 500 of 500, round trip median 50 ms,
  p95 67 ms, max 67 ms; gaps between arrivals median 17 ms, max 50 ms. The times come in steps of one frame
  (16.7 ms): the client handles network messages once a frame, so the frame rate sets the floor, and the stream's
  extra frames are queueing in the launchers. For voice: a jitter buffer of ~60-80 ms covers it locally; internet
  latency adds to this. The first pings' outliers (up to 3.8 s) came while the level was still loading (the test
  started at the session's start; it now waits for the player's vehicle). The server logs `zlib uncompress() failed,
  trying with a larger buffer` for each large message; harmless (it retries and succeeds).
- (2026-12-13) **The same account can't join twice**: the server disconnects the older connection of a name already
  on it ("Stale Client", `TNetwork.cpp`); a second player on one machine joins as a guest. Each game finds its
  launcher through the game setting `launcherPort` (BeamMP's `MPConfig.lua`; kept in `settings/settings.json`).
- (2026-12-13) **Two players on one machine** (dark and a guest, `dev/beammp.sh play` / `play 2`): both joined,
  chatted, drove and crashed the cars (no game crash); the plugin's `GetPositionRaw` gave both cars' positions (`Vehicle not found` until a
  car's first position update reaches the server; a player with no car has no vehicles: `GetPlayerVehicles` is nil).
  The timing test ran in each game with the same results as alone (median round trip 16-17 ms; stream 500 of 500,
  median 50 ms, max 69-75 ms). The second player's first pings again took up to 3.7 s: its test started before
  the server marked it synced (joining loads the others' cars), so a car existing isn't the right start signal.
- (2026-12-13) **The Linux launcher connects once**: after leaving a server it can't join again ("(Proxy) bind failed
  with error: 98", its proxy port still taken; BeamMP's docs list it). Close the game and start the launcher again.
- (2026-12-13) **Server on another machine on the local network** (both players' games on one PC, their tests
  running at the same time): every message back, no outliers (the test waits 10 s after the car appears). Round trip
  33.3 ms for every size up to 500 KB; stream 500 of 500, median 33-67 ms, max 67 ms; arrival gaps 33.3 ms. The LAN
  adds ~0.1 ms; the step from 17 to 33 ms is the frame: the gaps show both games at ~30 fps (two games running at
  once), and a round trip costs one frame (two under load). So the frame rate, not the network, sets the delay on a
  LAN; internet latency (tens of ms each way) is still untested and would add to it.
- (2026-12-15) **BeamNG.Earth on BeamMP, two machines** (game 0.41, BeamNG.Earth 1.11.3 and its server zip, BeamMP
  launcher 2.8.1): BeamMP supported 0.41 the day it came out. Its client mod checks the game's minor version
  (`scripts/BeamMP/modScript.lua`, `compatibleVersion`) and switches itself off on any other, so it can't be forced
  onto an unsupported version. The players' flow works: BeamNG.Earth's app starts BeamMP's launcher with the game,
  then Direct Connect in BeamMP's menu; the server's `Map` loads Earth's level and sends Earth's client zip.
  Scripted join, no clicks (dev mod, before joining turns it off): `MPCoreNetwork.login()` with no account = guest,
  then `MPCoreNetwork.connectToServer(ip, port, name, true)`.
- (2026-12-15) **One Steam account on two machines**: Steam warns that starting the game disconnects the other
  session; with Continue, the other machine's game kept running and stayed on the BeamMP server (it joined as a
  guest; BeamMP doesn't need Steam once running).
- (2026-12-15) **A player's car exists for others only once spawned in the session**: a car from before joining isn't
  synced. With no car of your own, BeamMP points the camera at another player's car, and the vehicle selector then
  tries to replace that one (refused): spawn a new one instead. Our test plugin saw no vehicles until then.
- (2026-12-15) **How BeamNG.Earth places other players**: each game has its own anchor (a lat/lon the level's origin
  sits on); a joining player is sent to the others' anchor ("sent to the others at ..."). Positions on the BeamMP
  server are each player's own game coordinates, so they mean nothing across players whose anchors differ: server
  code (radio range, ATC) must convert with each player's anchor (Earth's plugin knows them) before comparing. A
  player who teleports ~47 km gets a new anchor; the others' games switch that car off ("switched off here (far)")
  and back on when it comes near ("back on at x, y, z ... (our ground ...)"), placed in their own frame. Teleporting
  back next to the other car: both saw each other where they should be.
- (2026-12-15, #149) **Planes in the air across anchors**: a Strato at 14,000 ft flown by one player (test pilot),
  watched by another, both logging every 2 s. Near: the watcher's copy within ~10 m of the flier's own position (the
  2 s samples, not a lag measurement). Different anchors (the flier rebased): still in the right place, its height
  lower by the Earth's curvature at that range (21 m at 17 km, 70 m at 30 km: each game is a flat frame, so heights
  from the vehicle are not altitudes; traffic must use the flier's own altitude). The flier's rebase: Earth drops its
  packets for 1.5 s, so the plane stalls ~1.5 s on others' screens, then carries on (no jump). Far: switched off past
  30 km (`mpanchor.FAR_M`; "far (32 km): its packets dropped"), back on just inside it at its packet height ("back on
  at 198, -29856, z 4197 (our ground 0.00)"), not put on the ground; until then it stays active, just past the draw
  distance (BeamMP's name tag still shows it).
- (2026-12-15, #149) **What syncs of another player's plane**: BeamMP sends every electric that changes
  (`MPElectricsVE.lua`: rounded to 4 decimals, minus a skip list: `_filament` lights, throttle, airspeed, altitude,
  rpm, signals ...) and every input in `input.state` (so control surfaces and the Strato's rudder follow the flier).
  Seen live: flaps, strobe and landing light switches reached the other game within 2 s. But only changes are sent:
  a plane switched back on after being far showed flaps up and lights off while its pilot had them on, until they
  next change. State we rely on (lights, gear, flaps, transponder) has to come whole from our own data layer (#147).
- (2026-12-15, #149) **A start in the air in a session falls**: BeamNG.Earth's drop hold (a jump far off its loaded
  block) can't pause the game in BeamMP, so it holds only our car and zeroes its velocity, and gives back gravity but
  not the speed; that hold can also stay on (#153). Tests in a session start inside the block or move the watcher
  instead (Earth's teleport API).

## What it means for us (first read)

- **Our mod on an Earth server** would be one more zip in `Resources/Client/` and, if needed, a plugin in
  `Resources/Server/BeamNGFlight/`. Hosts add them like BeamNG.Earth's. Players who need the companion (voice, online
  data) run it themselves, the way Earth needs its app.
- **Other players' planes** arrive as ordinary vehicles, already placed in our frame by BeamNG.Earth's conversion:
  traffic (#34) can read their position from the vehicle within 30 km, but not their altitude (curvature, Findings)
  nor reliable switch state (only changes are sent); those come from our data layer (#147).
- **Radio control data** (frequency, push-to-talk, who's transmitting) fits events easily. A plugin can route by
  frequency: send a talker's audio only to players tuned to it.
- **Voice**: 8 kHz mu-law is ~8 KB/s per talker (~11 KB/s as base64), small next to what Earth already pushes. But
  events ride TCP through the launcher (game → launcher → server → launcher → game): latency and stutter on a lossy
  link are unmeasured. The alternative is our own voice relay beside the server, which panel hosts often can't run.
- **Time**: BeamNG.Earth's plugin sets the time of day for everyone. Our sim clock (AGENTS.md: the game's clock) follows
  it; no clock of our own to sync.

## Decision (dark, 2026-12-15)

Voice and our data are generic layers; the context picks the backend (radio spec Decided 5): in a BeamMP session
they run over BeamMP (events to a server plugin of ours, built first: #147); outside BeamMP, a worldwide flight
network of our own through the companion (#151, later). Two separate contexts, not one network. Other players' planes: BeamMP's vehicles near, BeamNG.Earth's air
traffic beyond its draw range (#150). Server hosting, bandwidth, accounts and abuse handling are their operators'.
Our mod already runs in a BeamMP session from the server's zip (2026-12-15).

Changed later the same day (dark, 2026-12-15): our own network first, through a Flight server we publish and
anyone runs (radio spec Decided 5, #151); BeamMP's backend parked (#147). The findings above stay for when it's
picked up.

## Open questions

1. Latency over the internet (one machine and a LAN measured, 2026-12-13): #148.
2. Answered (2026-12-15, #149): changed electrics and all inputs, not whole state (Findings).
3. Answered (2026-12-15): a dev's unpacked copy (`beamng_flight`) and the release zip (`beamng-flight.zip`) have
   different mod names, so on joining BeamMP switches the unpacked copy off and loads the server's zip. Testing a
   change in multiplayer means packing a zip (`tools/release.sh dev --dry-run`) and `client add`; the dev mod can be
   sent the same way (as `beamng-flight-dev.zip`) to keep the remote and the test pilot in a session.
4. Answered (2026-12-15, #149): they keep their height across anchors and come back on in the air (Findings).
5. Does the game's paused / slowed clock matter in multiplayer (BeamMP generally forbids pausing)? Part of #147.

#146 closed with this; the work is #147-#151, under the goals in #152.
