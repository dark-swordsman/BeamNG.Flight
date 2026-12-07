<h1 align="center">BeamNG.Flight</h1>

<p align="center">
  <a href="https://github.com/dark-swordsman/BeamNG.Flight/releases"><img src="https://img.shields.io/github/v/release/dark-swordsman/BeamNG.Flight?include_prereleases&label=version" alt="Version"></a>
  <a href="https://ko-fi.com/darkswordsman"><img src="https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=kofi&logoColor=white" alt="Ko-fi"></a>
  <a href="https://www.patreon.com/cw/darksw"><img src="https://img.shields.io/badge/Patreon-Support-F96854?logo=patreon&logoColor=white" alt="Patreon"></a>
</p>

A BeamNG.drive mod that adds a flight-sim experience to plane mods: instruments first, then autopilot, navigation,
airports and flight plans. Made for flying over [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth)'s
real-world terrain, and meant to work with any plane mod that uses the game's `airplaneSurfaces` controller.

BeamNG's own physics flies the plane; this mod adds what's around it.

> [!WARNING]
> **Vibecoded:** this is AI slop. Use at your own risk.

> [!NOTE]
> This software is in very early development. It will likely break a lot of things and does not have nearly as many features as are planned. Use at your own risk.

<img width="2495" height="1350" alt="image" src="https://github.com/user-attachments/assets/81478125-7d05-44c2-9f32-8052e80b31df" />

## Status

Early: the first release is out, and much is still to come. What works so far:

| Area | State | What works |
|---|---|---|
| Instruments (PFD) | ✅ Works | Attitude, airspeed, altitude, vertical speed, heading, AoA, g, radar altitude, course deviation |
| Autopilot | ✅ Basic | ROL, HDG, NAV, PIT, VS, ALT, SPD (auto-throttle); low speed protection; per-plane profiles |
| Airports | ✅ Works | Nearest airports, direct-to, airport info (OurAirports); runway, approach and PAPI lights in the world |
| Nav unit (MFD) | ✅ Works | Moving map, flight plan, saved plans, nearest, direct-to, info, system setup; day / night themes |
| Navigation | ✅ Works | Flight plans along great-circle legs, NAV coupling, CDI |
| Real autopilot modes | ⏳ Next | NAV armed / capture, ALT hold with preselect capture, FLC |
| Approaches | ⏳ Planned | Synthetic 3° glide path, approach mode |

Planes: flown mostly in the Strato HMX-105 and the CL-215; autopilot profiles also for the Avro Arrow and the Spitfire.
Other planes with the game's `airplaneSurfaces` controller get the instruments and the autopilot's lateral modes; the
vertical modes need a profile for the plane. Open work is tracked in
[issues](https://github.com/dark-swordsman/BeamNG.Flight/issues), the plan in [docs/ROADMAP.md](docs/ROADMAP.md).

## Install

Either from BeamNG.Earth's Add-ons page, or download `beamng-flight.zip` from the
[latest release](https://github.com/dark-swordsman/BeamNG.Flight/releases/latest) and put it in
`<user folder>/mods/` (BeamNG's user folder, where `mods/` and `settings/` live). Don't unpack it.

**Have an idea? [Submit it!](https://github.com/dark-swordsman/BeamNG.Flight/issues/new)**

## Development

The repository root is the mod root. Link it into the game as `<user folder>/mods/unpacked/beamng_flight` (the game
follows symlinks), and build the airport data once with `tools/build_airports.py` (downloads OurAirports' data; the
file is gitignored, releases build it fresh). Reload with Ctrl+L (GE Lua), Ctrl+R (vehicle Lua), F5 (UI). Notes for contributors and agents are
in `AGENTS.md` and `docs/`.

Airport and runway data: [OurAirports](https://ourairports.com/data/), public domain.
