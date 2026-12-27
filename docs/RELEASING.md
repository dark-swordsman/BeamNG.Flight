# Releasing

Two channels, both built and published by `tools/release.sh` from `main`:

| | Dev build | Stable release |
|---|---|---|
| Version | `X.Y.Z-dev.N` (counted by the script) | `X.Y.Z` |
| On GitHub | a pre-release | the latest release |
| Who gets it | testers who download it by hand | players: BeamNG.Earth's Add-ons page installs the newest non-prerelease release; the README links "latest" |
| Qualifies when | the issues it closes were tested in game as usual, and the script's checks pass | the smoke test below passes, and dark approves the notes |
| Notes | the commits since the previous tag, generated | written for players, everything since the last stable release |

dark decides both. An agent offers a dev build after closing an issue that changes what players see, and a stable
release when the dev builds have settled; it never cuts one unasked. The split follows what other sim add-ons do
(a stable snapshot plus a development build that has every change, tested but not release-checked) and how mod
managers treat GitHub pre-releases (not offered to players).

Versions follow semver; in 0.x a minor version is new features, a patch only fixes. Dev builds count toward the next
minor version: after `0.2.0` they're `0.3.0-dev.1`, `.2`, ... and `tools/release.sh stable` then releases `0.3.0`. A
fix-only release in between is named by hand (`tools/release.sh 0.2.1`).

**Milestones are releases** (dark, 2026-12-10, #144). The next stable version has a milestone (`0.3.0`) holding what
must be done before it (sub-issues, and parent issues that are its release goals: AGENTS.md "Work is GitHub
issues"), plus a checklist issue (`Release 0.3.0`) with the release steps. An issue goes in only by
choice; moving one out is a decision too, noted on it. The players' notes start from the issues closed in it. After
the release, close it and open the next one (`0.4.0`) when its scope is agreed with dark.

**What a release holds** (both channels; `tools/release.sh` builds and attaches all of it):

| File | For |
|---|---|
| `beamng-flight.zip` | the mod |
| `beamng-flight-companion.py` | the companion add-on |
| `beamng-flight-server-linux-amd64`, `-windows-amd64.exe`, `-macos-arm64`, `-macos-amd64` | the Flight server (`server/`, #157), for whoever hosts one (`docs/guide/hosting.md`) |

The server needs Go (1.22 or newer) on the releasing computer, which builds it for every system; without Go the
script stops. The Linux one is started for a second to check its version. The Windows and macOS ones are neither
signed nor run, which the guide says.

## Dev build

    tools/release.sh dev --dry-run
    tools/release.sh dev

**Companion install steps (every release, for now).** BeamNG.Earth can't yet install a mod and its companion from
one repository (TecnaGamer/BeamNG.Earth#1679), so players add the companion by hand. `tools/release.sh` puts
`tools/release-notes-companion.md` (the how-to) at the top of every release's notes, dev and stable, while that file
exists. Keep it current when the companion's local-list entry changes; delete it once #1679 lands and the Add-ons
page installs both (dark, 2026-12-09).

## Stable release

1. **Notes.** The agent drafts them from `git log vLAST..HEAD` (`vLAST` the last stable tag, not a dev build) and
   the issues closed since: grouped by feature for players, small steps folded into the feature they belong to,
   internal work (docs, tools, refactors) left out or in one line. dark reads and approves them.
2. **Dry run**: `tools/release.sh stable --dry-run` (or `X.Y.Z`). It checks Lua, JS and JSON syntax, the in-game guide,
   the Flight server's Go tests, personal info, that shipped code never uses the dev-only mod, and the zip's layout,
   builds the files above (the version written into each) in a temp folder and prints their paths.
   Check that the data and network chapter (`docs/guide/data.md`) still lists every connection the release makes.
3. **Smoke test**, below, with that zip.
4. **Release**: `tools/release.sh stable --notes-file NOTES.md` once dark says so.

## Smoke test (about 15 minutes)

The release zip as a player gets it on a first install: no symlinked development copy, no saved settings or layout.
(The upgrade path is what the development copy runs every day; a missing default only shows on a fresh install.)
`tools/smoke.py` does the setting up, the checks it can, and the putting back; dark flies.

1. Game closed: `python3 tools/smoke.py setup <zip>`. It moves the development copy, our settings and layout and the
   shape cache to `<user folder>/beamng_flight_smoke/`, and puts the zip in `mods/` as `beamng-flight.zip`. The
   dev-only mod stays, for the remote; players don't have it, which the release script's check covers.
2. Start the game with BeamNG.Earth and spawn the Strato HMX 920 (`aerobatic`). The instruments come up in the
   fresh BeamNG.Flight layout (no car apps; BeamNG.Earth's credits, connection and status bar) with the Getting
   Started panel in the middle; its layout list shows BeamNG.Flight IN USE. Close it. Check: `python3 tools/smoke.py check --version X.Y.Z --model aerobatic` passes.
3. Fly: take off, engage HDG and ALT, set a direct-to an airport and let the autopilot follow it for a minute. The
   MFD's HELP page opens. Anything odd counts.
   Radio: on **RADIO**, put a nearby airport's ATIS in standby (from its INFO page) and swap: it's heard, with the real
   weather while the companion runs and "weather not available" without it.
   Network: start the release's Flight server, join it on **SYS**, NETWORK, with a second game or `dev/talker.py`: each
   shows as a player and hears the other on the same frequency.
4. A plane from another mod: `python3 tools/smoke.py plane cl215 vehicles/cl215/unbranded.pc`, then
   `check --version X.Y.Z --model cl215`. The PFD reads; the autopilot engages or shows `inactive` with a reason.
5. Another map: `python3 tools/smoke.py map west_coast_usa`, spawn a plane, `check --version X.Y.Z`. Our layout is
   BeamNG.Earth's only, so here the game's own layout shows: add the BeamNG.Flight app by hand. The PFD works.
6. Close the game, `python3 tools/smoke.py log` once more (the log is complete then), then
   `python3 tools/smoke.py restore`.

`check` fails on: a missing or wrong version, the mod loaded from anywhere but the zip, a source in `error`, the
plane not detected, and any `E` line in `beamng.log` naming our mod or its files. It lists our `W` lines to read.
