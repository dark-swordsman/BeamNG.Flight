# BeamNG.Flight

A BeamNG.drive mod that adds a flight-sim experience to plane mods: instruments first, then autopilot, navigation,
airports and flight plans. Made for flying over [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth)'s
real-world terrain, and meant to work with any plane mod that uses the game's `airplaneSurfaces` controller.

BeamNG's own physics flies the plane; this mod adds what's around it.

Status: early setup, nothing to use yet.

> [!WARNING]
> **Vibecoded:** this is AI slop. Use at your own risk.

> [!NOTE]
> This software is in very early development. It will likely break a lot of things and does not have nearly as many features as are planned. Use at your own risk.

<img width="2495" height="1350" alt="image" src="https://github.com/user-attachments/assets/81478125-7d05-44c2-9f32-8052e80b31df" />

## Development

The repository root is the mod root. Link it into the game as `<user folder>/mods/unpacked/beamng_flight` (the game
follows symlinks), and build the airport data once with `tools/build_airports.py` (downloads OurAirports' data; the
file is gitignored, releases build it fresh). Reload with Ctrl+L (GE Lua), Ctrl+R (vehicle Lua), F5 (UI). Notes for contributors and agents are
in `AGENTS.md` and `docs/`.

Airport and runway data: [OurAirports](https://ourairports.com/data/), public domain.
