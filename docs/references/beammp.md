# BeamMP (multiplayer mod)

Sources for `docs/feature-specs/beammp-research.md` (#146). BeamMP's docs are thin on the plugin protocol, so most of
it comes from the source code. Local copies (clones at the versions read): `docs/references/local/beammp/`.

## BeamMP-Server (source, v3.9.3)

- Where: https://github.com/BeamMP/BeamMP-Server (tag `v3.9.3`; releases page for the binaries). Local copy:
  `docs/references/local/beammp/BeamMP-Server-v3.9.3/`.
- What we took: `src/TConfig.cpp` (AuthKey required), `src/TNetwork.cpp` (player auth against `/pkToUser`, packet size
  limits, compression), `src/TServer.cpp` (`HandleEvent`: event format, TCP only, built-in names blocked),
  `src/LuaAPI.cpp` and `src/TLuaEngine.cpp` (plugin API, `luaL_openlibs`, HTTP client), README (dependencies).

## BeamMP client mod (source, commit 3a4b778, 2026-12-03)

- Where: https://github.com/BeamMP/BeamMP. Local copy: `docs/references/local/beammp/BeamMP-client-mod/`.
- What we took: `lua/ge/extensions/MPGameNetwork.lua` (`TriggerServerEvent`, `AddEventHandler`, launcher port 4445),
  `MPCoreNetwork.lua` (launcher port 4444), `MPModManager.lua` (mods deactivated on joining, the whitelist).

## BeamMP documentation

- Where: https://docs.beammp.com/server/create-a-server/ (setup, `ServerConfig.toml`, `Resources/Client`),
  https://docs.beammp.com/server/server-maintenance/ (config keys).
- What we took: setup steps, AuthKey needed to be listed, client mods in `Resources/Client`.

## BeamNG.Earth's BeamMP support (source, `beammp/` and `mod/`, dev branch 2026-12-12)

- Where: https://github.com/TecnaGamer/BeamNG.Earth (`beammp/README.md`, `beammp/Server/BeamNGEarth/main.lua`,
  `mod/beamng_earth/lua/ge/extensions/beamngEarth/mpsession.lua`). Local: dark's fork (CLAUDE.local.md).
- What we took: server zip layout, anchors for positions across rebases, time and weather sync, bulk data as base64
  chunks over events (24 KB, paced), the launcher's `Zp` message limit, its Docker image.

## Hosting (secondary: community and commercial pages)

- Pterodactyl eggs: https://eggs.pterodactyl.io/ (BeamMP egg: downloads the official binary);
  https://forum.beammp.com/t/pterodactyl-docker-image-and-egg/116.
- Community Docker images: https://hub.docker.com/r/rouhim/beammp-server, https://github.com/Darco2903/docker-beammp,
  https://hub.docker.com/r/mbentley/beammp-server.
- What we took: how servers are commonly hosted (panel containers, Docker images, the bare binary).
