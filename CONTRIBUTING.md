# Contributing to BeamNG.Flight

Thanks for wanting to help. Bug reports, plane profiles, fixes and ideas are all welcome. This page covers how to set
up the mod for development and how to send changes in. For how to *use* the mod, see the
[player guide](docs/guide/README.md).

## Talk first

Work is tracked in [issues](https://github.com/dark-swordsman/BeamNG.Flight/issues), labelled by the area of
[docs/ROADMAP.md](docs/ROADMAP.md) they belong to; a release's milestone (`0.3.0`) lists what has to be done before it. Issues are opened for bugs and for work the mod has taken on; new ideas
start in [Discussions](https://github.com/dark-swordsman/BeamNG.Flight/discussions/categories/ideas) and become issues when they're picked up. Before you start on something
bigger than a typo, comment on its issue (or start an idea) and say what you plan to do. The mod changes fast, and a short talk first saves you from building
something that's already half done or headed another way.

Reference the issue in your commits and pull request (`#12`).

## Set up

You need BeamNG.drive, and for most features [BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth).
`<user folder>` below is BeamNG's user folder, where `mods/`, `settings/` and `beamng.log` live.

1. **Clone the repo and link it into the game.** The repository root is the mod root. Link it as
   `<user folder>/mods/unpacked/beamng_flight` (a symlink on Linux, a directory junction on Windows); the game
   follows links, so your edits take effect on the next reload. Remove the release zip from `mods/` if you have it,
   so the two don't load at once.
2. **Build the airport data** once: `python3 tools/build_airports.py`. It downloads OurAirports' data and writes
   `lua/ge/extensions/beamngFlight/data/airports.tsv`, which is gitignored (releases build it fresh). With
   BeamNG.Earth installed you can read its cached copy of the first two files instead (the frequencies and navaids
   are still downloaded): `--from <folder with airports.csv and runways.csv>`.
3. **Optional: the dev tools.** `dev/beamng_flight_dev/` is a separate, development-only mod; link it as
   `<user folder>/mods/unpacked/beamng_flight_dev`. Its UI app **Mod Dev Tools** reloads single parts of the mod with
   a click and has testing switches (infinite fuel, autopilot trace and others). It's never released.

## Reload after an edit

- **UI** (`ui/`): changes show by themselves when you save; F5 if one doesn't.
- **Vehicle Lua** (`lua/vehicle/`): Ctrl+R in the plane.
- **Game-side Lua** (`lua/ge/`): the Mod Dev Tools app, or in the game's Lua console (GE context):
  `extensions.unload('beamngFlight_core'); extensions.load('beamngFlight_core')`. Ctrl+L also works, but it reloads
  all game-side Lua, BeamNG.Earth included, and takes a while.

A reload turns the autopilot off. The mod's lines in `beamng.log` contain `beamngFlight`: check them after a reload.

## Before you write code

Read [AGENTS.md](AGENTS.md). It's written for AI coding agents, but it's the project's rule book for everyone: how the
mod is built, naming, how we talk to BeamNG.Earth, and the habits that keep it from breaking the game (every part
fails loudly on its own, no unbounded loops, hook instead of editing other mods' files). The short version:

- **Read the code you're hooking** first, and [docs/QUIRKS.md](docs/QUIRKS.md) for what's surprising about BeamNG,
  plane mods and BeamNG.Earth.
- **Never edit** the game's, BeamNG.Earth's or a plane mod's files. Hook them, and undo the hook cleanly.
- **Behave like real avionics.** Check how real units work, from real documentation, before designing a feature, and
  list the sources in `docs/references/`.
- **Keep it small.** The simplest thing that works; no settings or abstractions until they're needed.
- **Comments say why**, and each feature has a short plain comment saying what it does.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) gives the overall layout; `docs/feature-specs/` has the specs.

### Working with an AI agent

Fine by us, as long as you check what it writes. Point it at `AGENTS.md` (Claude Code reads it through `CLAUDE.md`).
Put anything specific to your machine (paths, local setup) in `CLAUDE.local.md`, which is gitignored.

## Contributing a plane profile

The easiest useful contribution: a profile lets the autopilot fly a plane's vertical modes and SPD.
[Planes: writing a profile yourself](docs/guide/planes.md#writing-a-profile-yourself) explains the fields and how to
try one without touching the mod.

To send one in:

1. Add `lua/ge/extensions/beamngFlight/planes/<vehicle>.lua`, named after the plane's vehicle name (its jbeam folder).
   Start from a similar plane's file; `default.lua` documents every field.
2. Add `<vehicle>.md` next to it with what you found: where the plane mod comes from, its version, control signs, how
   it flies under the autopilot, anything odd. The other `.md` files there are examples. They stay out of the release.
3. Add the plane to the table in [docs/guide/planes.md](docs/guide/planes.md#which-planes-work), with what you tested.
4. Open a pull request, or attach the files to a
   [Planes discussion](https://github.com/dark-swordsman/BeamNG.Flight/discussions/categories/planes) if git isn't your thing.

Say which modes you flew and how (climbs, descents, holding altitude, turns, SPD), and on which version of the plane
mod.

## Pull requests

- One change per pull request, linked to its issue.
- Say what you tested in game and how. There are no automated tests: the game is the test.
- Update the player guide (`docs/guide/`) when you change something a player sees, then run `python3 tools/guide.py`
  to rebuild its in-game copy (the MFD's HELP page) and commit both.

## Keep personal information out

Everything in the repo is public. In code, comments, docs and commit messages:

- no absolute paths from your machine: write `<game>` for the BeamNG.drive install folder and `<user folder>` for
  BeamNG's user folder;
- no real names, emails or machine names (your git author line is your own call);
- nothing copied from logs or settings that identifies your machine or account.

Check your staged changes before committing, e.g. `git diff --cached | grep -nE 'home/|Users|@'`.

## Releases

Releases are dark's call: dev builds (`X.Y.Z-dev.N`, GitHub pre-releases, for testing) and stable releases
(`X.Y.Z`), both made with `tools/release.sh` ([docs/RELEASING.md](docs/RELEASING.md)). Please don't bump versions or
tag in a pull request.

## License

BeamNG.Flight is MIT-licensed ([LICENSE](LICENSE)). By contributing you agree that your contribution is released
under the same license.
