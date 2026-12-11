<h1 align="center">BeamNG.Flight</h1>

<p align="center">
  <a href="https://github.com/dark-swordsman/BeamNG.Flight/releases"><img src="https://img.shields.io/github/v/release/dark-swordsman/BeamNG.Flight?label=version" alt="Version" width="192"></a>
</p>

<p align="center">
  <a href="https://discord.gg/rhZ2mUX5Qb"><img src="https://img.shields.io/badge/Discord-Join-5865F2?logo=discord&logoColor=white" alt="Discord"></a>
  <a href="https://ko-fi.com/darkswordsman"><img src="https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=kofi&logoColor=white" alt="Ko-fi"></a>
  <a href="https://www.patreon.com/cw/darksw"><img src="https://img.shields.io/badge/Patreon-Support-F96854?logo=patreon&logoColor=white" alt="Patreon"></a>
</p>

A BeamNG.drive mod that adds a flight-sim experience to plane mods.

Made for flying over [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth)'s real-world terrain, and meant to
work with any plane mod that uses the game's `airplaneSurfaces` controller. BeamNG's own physics flies the plane; this
mod adds what's around it.

> [!IMPORTANT]
> **Unofficial.** BeamNG.Flight is a fan-made mod. It isn't affiliated with, endorsed by or supported by BeamNG GmbH
> (BeamNG.drive) or the BeamNG.Earth project. Please don't send its bugs to them:
> [open an issue here](https://github.com/dark-swordsman/BeamNG.Flight/issues/new/choose).

> [!WARNING]
> **Vibecoded:** this is AI slop. It's also in very early development: it will likely break things, and has far fewer
> features than planned. Use at your own risk.

<img width="2495" height="1350" alt="image" src="https://github.com/user-attachments/assets/81478125-7d05-44c2-9f32-8052e80b31df" />

## Status

What works so far:

| Area | State | What works |
|---|---|---|
| Instruments (PFD) | ✅ Works | Attitude, airspeed, altitude, vertical speed, heading, AoA, g, radar altitude, course deviation |
| Autopilot | ✅ Basic | ROL, HDG, NAV, PIT, VS, ALT, SPD (auto-throttle); low speed protection; per-plane profiles |
| Airports | ✅ Works | Nearest airports, direct-to, airport info (OurAirports); runway, approach and PAPI lights in the world |
| Nav unit (MFD) | ✅ Works | Moving map, flight plan, saved plans, nearest, direct-to, info, system setup; day / night themes |
| Navigation | ✅ Works | Flight plans along great-circle legs, NAV coupling, CDI |
| Real autopilot modes | ⏳ Next | NAV armed / capture, ALT hold with preselect capture, FLC |
| Approaches | ⏳ Planned | Synthetic 3° glide path, approach mode |

Planes: flown mostly in the [Strato HMX 920](https://www.beamng.com/resources/40510/) and the [CL-215](https://www.beamng.com/resources/34582/); autopilot profiles also for the
[Avro Arrow](https://www.beamng.com/resources/2570/) and the [Spitfire](https://www.beamng.com/resources/31314/).
New in the dev builds: the [Boeing 737-100](https://www.beamng.com/threads/boeing-737-100.103858/) (from the BeamNG
forum), with the full autopilot; its FLC still oscillates in the climb
([#137](https://github.com/dark-swordsman/BeamNG.Flight/issues/137)).
Other planes with the game's `airplaneSurfaces` controller get the instruments and the autopilot's lateral modes; the
vertical modes need a profile for the plane.

**Tested on Linux only** (BeamNG.drive's native Linux build). Nothing in the mod is meant to be Linux-specific, but it
has never been run on Windows: if you try it there, please say how it went (an
[issue](https://github.com/dark-swordsman/BeamNG.Flight/issues) for a bug, or a
[discussion](https://github.com/dark-swordsman/BeamNG.Flight/discussions) if it works).

The plan is in [docs/ROADMAP.md](docs/ROADMAP.md).

## Install

**From BeamNG.Earth's Add-ons page (recommended).** Press **Add from GitHub**, enter `dark-swordsman/BeamNG.Flight`,
and install it. The page installs the latest stable release and keeps it updated.

**By hand.** Download `beamng-flight.zip` from the
[latest release](https://github.com/dark-swordsman/BeamNG.Flight/releases/latest) and put it in
`<user folder>/mods/` (BeamNG's user folder, where `mods/` and `settings/` live). Don't unpack it.

**The companion (dev builds, optional).** Some features need the internet, which game mods can't reach: today, real
weather (METARs) for the radio's ATIS. A small Python program, `beamng-flight-companion.py`, fetches it beside the
game, run by BeamNG.Earth. It's a separate file from the zip, and for now it has to be added by hand: BeamNG.Earth's
Add-ons page installs only one file per repository, the mod
([TecnaGamer/BeamNG.Earth#1679](https://github.com/TecnaGamer/BeamNG.Earth/issues/1679) asks for both). The steps are
at the top of each release's notes. Without it the mod works; the ATIS says "weather not available". What it sends:
[data and network](docs/guide/data.md).

Want to test what's coming? The [pre-releases](https://github.com/dark-swordsman/BeamNG.Flight/releases) are dev
builds (`-dev.N`): every change so far, tested but not release-checked. The Add-ons page doesn't install them: install
one by hand, as above. Bug reports welcome.

## Quick start

1. **The instruments.** With BeamNG.Earth, the mod makes a "BeamNG.Flight" UI layout for flying (the instruments and
   BeamNG.Earth's own apps, no car apps) and switches to it the first time; the Getting Started panel explains, and
   can switch back. The plane icon's **SETTINGS** make, copy and pick layouts. Elsewhere, add the app yourself: UI
   apps editor (**UI Apps > Edit apps**), **Add app**, **BeamNG.Flight**, save. The PFD sits bottom middle, the
   autopilot panel next to it, the MFD top right.
2. **Alt+0** hides or shows the instruments.
3. **Zero the radar altimeter** once per plane: parked, MFD **SYS** page, **ZERO RA**.
4. In the air, **Alt+1** engages the autopilot. Set the bugs on its panel (scroll on a value) and pick a mode: HDG,
   NAV, ALT, VS, FLC, SPD.
5. For navigation, go to the MFD's **NRST** page and double-click an airport to go direct to it, then press **NAV**.

| Key | Action | Key | Action |
|---|---|---|---|
| Alt+0 | Hide / show instruments | Alt+H / J | Heading bug −5° / +5° |
| Alt+1 | Autopilot on / off | Alt+PgDn / PgUp | Altitude bug −100 / +100 ft |
| Alt+2 / 3 / 4 / 5 | HDG / ALT / VS / FLC | Alt+End / Home | VS bug −100 / +100 ft/min |

NAV and SPD have no default key: use the panel, or bind them in Options > Controls.

## Help

The **[player guide](docs/guide/README.md)** covers it all: [getting started](docs/guide/getting-started.md),
[controls](docs/guide/controls.md), [the MFD](docs/guide/mfd.md), [the autopilot](docs/guide/autopilot.md),
[planes and profiles](docs/guide/planes.md) and [troubleshooting](docs/guide/troubleshooting.md).

Made for BeamNG.Earth: elsewhere you get the instruments and the autopilot, but no meaningful airports or map.

**Found a bug? [Open an issue!](https://github.com/dark-swordsman/BeamNG.Flight/issues/new/choose)**
Questions, ideas and plane requests: [Discussions](https://github.com/dark-swordsman/BeamNG.Flight/discussions).

## Development

The repository root is the mod root. Link it into the game as `<user folder>/mods/unpacked/beamng_flight` (the game
follows symlinks), and build the airport data once with `tools/build_airports.py` (downloads OurAirports' data; the
file is gitignored, releases build it fresh). Reload with Ctrl+L (GE Lua), Ctrl+R (vehicle Lua), F5 (UI).
**[CONTRIBUTING.md](CONTRIBUTING.md)** has the full setup and how to send changes in; the project's rules are in
[AGENTS.md](AGENTS.md), the rest in `docs/`.

Airport and runway data: [OurAirports](https://ourairports.com/data/), public domain.
