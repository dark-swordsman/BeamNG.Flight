# Rules for agents

BeamNG.Flight is a BeamNG.drive mod that adds a flight-sim experience to plane mods: instruments, autopilot,
navigation, airports and flight plans, mainly over BeamNG.Earth's real-world terrain. BeamNG's own physics flies the
plane (the plane mod's jbeam aero). Where it can't make a plane fly like the real one (thrust, drag; the game offers
no way to change its aero model), we correct it, as little as needed, from real data, each change logged in
`docs/feature-specs/flight-model.md` (dark, 2026-12-10; before that the rule was "never write a flight model"). Where
the corrections live (per plane, in our mod, or a mod of their own) is #124.

## Before you start

- Read `docs/QUIRKS.md` before touching game, plane-mod or BeamNG.Earth code, and a plane's
  `lua/ge/extensions/beamngFlight/planes/<model>.md` before touching anything for that plane.
- Anything that changes how a plane flies (thrust, drag, lift, the air it sees), even in a local test copy: read
  `docs/feature-specs/flight-model.md` first and add the change, why and its evidence to its decision log in the
  same commit.
- Work is tracked as GitHub issues on the repo, grouped by milestones that match `docs/ROADMAP.md` (`gh issue list`).
  Open an issue for new work or a deferred idea; reference it in commits (`#12`) and close it when done. Docs hold
  the specs and findings, issues hold what's left to do. Public issues are bugs only: other people's ideas and plane requests start
  in Discussions (Ideas, Planes), and one becomes an issue, linking the discussion, when dark takes it on.
- Specs live in `docs/feature-specs/`, one per feature, and only when a feature needs one. `docs/ROADMAP.md` (once
  agreed) holds the milestones.
- Read the code you're about to hook before writing the hook. Reference copies: BeamNG.Earth at
  `<user folder>/mods/unpacked/beamng_earth/`, the game's `lua/` and `ui/` in `<game>` (the install folder), plane mods
  as zips in `<user folder>/mods/repo/`. `<user folder>` is BeamNG's user folder (`mods/`, `settings/`, `beamng.log`).
  Read, never write: BeamNG.Earth's copy is overwritten by its launcher on every start, and plane mods aren't ours.
  The actual paths on a given machine are in `CLAUDE.local.md` when it exists.

## How the mod is built

- The repo root is the mod root: only game folders (`lua/`, `scripts/`, `ui/`, …) ship. Docs and tools stay out of
  the release zip.
- Names: mod folder `beamng_flight`, GE extensions `beamngFlight_*` (files in `lua/ge/extensions/beamngFlight/`),
  vehicle extensions in `lua/vehicle/extensions/beamngFlight/`, UI apps in `ui/modules/apps/BeamNGFlight*/`.
  `scripts/beamng_flight/modScript.lua` sets the GE extensions' unload mode to `manual`.
- The companion add-on (`companion/`, a program beside the game for what game Lua can't do, like reaching the
  internet): one module per part, packed into one file for release; its rules are in `docs/feature-specs/companion.md`.
- Talk to BeamNG.Earth through its modding API, `beamngEarth_api` (versioned, `api.version()` / `api.has(name)`), not
  its internals. Reach for an internal only when the API lacks something, name the exact function in a comment, and
  check it exists before use.
- When BeamNG.Earth lacks something we need, does it in a way that doesn't suit flying, or does something we don't
  want, pick one of four routes and note it on the issue (label `beamng-earth`):
  1. Do it ourselves: hook an internal (as above), work around it, or build it on the game's own systems (BeamNG's
     Lua, engine calls) or other sources. Fine as a stopgap; a hook breaks when they change it.
  2. Fix it in BeamNG.Earth with a pull request upstream (TecnaGamer/BeamNG.Earth). Never by editing its files here.
  3. Ask them to put something they already have into the API.
  4. Ask them for a feature they don't have.
  Rule of thumb: the world (terrain, weather, traffic, airports' data) is theirs, so it should end up in 2-4, with 1
  meanwhile; flying and avionics are ours. Routes 3 and 4 don't go upstream one by one: add the wish (or a tally line
  to an existing one) in `docs/earth-api-wishlist/`, which says when a theme is ready to become one request (a hook
  breaking, a wish coming back). dark decides when to file.
- Plane-agnostic: read what every BeamNG plane has (the vehicle object, `airplaneSurfaces`' electrics) before anything
  one plane mod adds. Where a plane differs (control signs, its own electrics), keep that in a per-plane profile, not
  scattered through the code.
- Fail loudly, not silently. Each part runs in `pcall`, checks its hook targets exist, and reports an error or
  `inactive` with a reason, visibly in the UI and in the log. A broken part never breaks the others.
- Bounded loops. Our code runs on the game's main thread, where `pcall` catches errors but not hangs: a loop that
  never ends freezes the whole game. No recursion (tail calls included) or `while` / `repeat` over game or user data
  without a cap on its iterations, unless every pass plainly moves toward the end (an index advancing through a
  string or list); hitting a cap logs an error and stops. (The navigator's sequencing once looped
  forever and hung the game, 2026-12-06; #47.)
- Hook, don't edit. Never change BeamNG.Earth's, the game's or a plane mod's files; undo hooks cleanly when a part is
  turned off.
- Testing changes to a plane mod (dark asks, e.g. the 737-100's thrust, #115): only in a local unpacked copy in
  `<user folder>/mods/unpacked/`, with the original zip set aside outside `mods/`, never in this repo and never
  shared. Many plane mods forbid redistributing modified versions; a copy for our own testing stays on dark's
  machine. Mark every change in the code with a `LOCAL TWEAK (BeamNG.Flight testing, dark, <date>):` comment saying
  what and why, keep the author's original line in it, and note in the plane's `planes/<model>.md` and flight files
  which version was flown. `grep -rn 'LOCAL TWEAK'` lists them.
- Behave like real avionics. Before designing how a feature works (modes, buttons, what couples to what), check how
  real units generally do it and follow that, in generic terms (no product names or one maker's exact layout). Note
  where we deliberately differ, and why. Check it against real documentation (pilot's guides, flight manual
  supplements, FAA handbooks, rules), not memory, and list what you used in `docs/references/` (below).
- The sim is the world: anything worked out from the flight (ETA, timers, departure time, later fuel and logs) uses
  game time and the game's clock, which can be stopped, paused, slowed or set anywhere. Real time is only a display
  option. Same for place: "local" means the sim's place and time zone, not the computer's.
- Every connection is listed: anything that adds or changes a network or local connection (the companion's sources,
  its port, what is sent) updates the player guide's data and network chapter, `docs/guide/data.md`, in the same
  commit.
- Keep it small. Prefer the simplest thing that works; don't add settings, options or abstractions until a second
  user needs them.

## Knowledge

- References: the real-world documentation a feature is based on goes in `docs/references/<topic>.md`, one file
  per topic (autopilot, navigation, …): each document's title, number / edition, where to get it, and what we took
  from it with section and page. Say when a source is secondary (a forum, a sim's wiki) and prefer primary ones.
  Specs and code cite these files. Product names are fine there (it's a citation); the design stays generic. Links
  only: no copies of the documents in the repo.

- A value that's a user preference (sizes, steps, timings, units) goes in one named default (e.g. the UI's
  `SETTINGS` object) and on the list in `docs/SETTINGS.md`, for the future settings panel.

- Keep personal information out of tracked files: no absolute paths from your machine, names, emails or machine
  details. Use `<game>` / `<user folder>`; machine-specific notes go in the gitignored `CLAUDE.local.md`.
- When you learn something non-obvious about BeamNG, its Lua/UI, plane mods in general or BeamNG.Earth, add a dated
  line to `docs/QUIRKS.md`; about one plane mod, to `lua/ge/extensions/beamngFlight/planes/<model>.md` (next to its
  profile, kept out of the release zip). Flight test data for a plane (what was flown, results, what changed after, the
  autopilot trace from the log) goes in `planes/<model>/YYYY-MM-DD-flight-N.md`, one file per session, Markdown only
  (the release leaves out `.md`).
- Comments explain why, especially where behavior depends on someone else's code.
- Every feature explains itself in the code, for someone who has never read the specs: a short plain comment where it
  lives saying what it does and how it behaves (e.g. how a mode arms, captures and hands over to the next), in plain
  words with terms spelled out once, and where it follows real units, the `docs/references/` file it comes from. Add
  it when writing the feature, and fill it in when touching older code that lacks one.
- Code tags: what isn't worth an issue yet goes in a tagged comment where it would change the code (`-- TAG:` in Lua,
  `// TAG:` in JS), so it can be found by grep and gone through when there's time (`grep -rnE '(LATER|PERFORMANCE):'
  lua ui dev`). Promote one to an issue when it becomes real work. The tags (add one here before using it):
  - `LATER:` an improvement: a better way, a known limit, an automatic version of something manual.
  - `PERFORMANCE:` a known cost to keep an eye on: what it costs, when it would matter, and the cheaper way if it does.

## Testing and releases

- Crash reports: only when dark asks for one or you notice a crash while working. One folder per crash in the
  gitignored `crash-reports/`, named by the crash time `YYYY-MM-DD-HH-MM-SS`, with a `summary.md` (basic info:
  versions, what was happening, verdict, what was found and how) and other files only when they add something (a log
  tail, the crashing stack, the game's minidump from `<user folder>/temp/crashReports/`). Linux core dumps:
  `coredumpctl list` / `coredumpctl info <pid>`; never copy the core itself (gigabytes).

- Development: the repo is symlinked as `<user folder>/mods/unpacked/beamng_flight` (the game follows symlinks).
  Reload vehicle Lua with Ctrl+R. UI files reload by themselves when saved (docs/QUIRKS.md): don't reload the UI
  or ask for F5 after a UI edit; F5 only if a change doesn't show. Ctrl+L (all GE Lua) also restarts much of
  BeamNG.Earth and takes a while: to reload only our GE code, run `extensions.unload('beamngFlight_core'); extensions.load('beamngFlight_core')`
  in the game's Lua console (GE context). Ask for Ctrl+L only when that isn't enough.
- Dev tools: `dev/beamng_flight_dev/` is a separate, development-only mod (linked as
  `<user folder>/mods/unpacked/beamng_flight_dev`; never released: `dev/` isn't a game folder). Its UI app "Mod Dev
  Tools" reloads single GE or vehicle extensions of our mods with a click and has testing switches (infinite fuel,
  autopilot trace, cabin filter, BeamNG.Earth CPUs: `beamngFlightDev_tools`; a flight recorder for test flights, `beamngFlightDev_recorder`, charts at `/flight` and summaries by `dev/flightlog.py`; a test pilot that flies scripted test plans through our autopilot without dark, `beamngFlightDev_testpilot` with plans in `dev/testplans/`; both in docs/TESTING.md; the CPU cap goes through `dev/cpucap.py`, which
  `dev/earth.sh` starts along with BeamNG.Earth). `beamngFlightDev_web` serves a debug page for a browser on the same machine,
  `http://127.0.0.1:51918/` (the live flight state as a tree; `/state.json` for scripts). Its GE extension `beamngFlightDev_remote`
  takes commands from `dev/remote.py` (UDP, 127.0.0.1 only): reload our code yourself after an edit
  (`python3 dev/remote.py reload beamngFlight_core`, which also reloads the vehicle side) and query the game
  (`python3 dev/remote.py lua '<GE Lua>'`, `vlua '<vehicle Lua>'` for the player's vehicle). A reload disconnects the autopilot: not while dark is mid-test without
  asking. Point dark at Mod Dev Tools rather than Ctrl+L when they reload by hand.
- Stream goals: while OBS is running, keep the goal list on dark's stream current with `dev/goals.py` (its docstring
  has the commands; it does nothing when OBS isn't running). One run per issue or task: the title names it, with the
  issue's name, no project name (it gets cut off on stream: "#46: SPD without the autopilot"), and the goals are its steps and tests, short.
  Starting a new issue or task: set the title, `set` its goals (clears the timer) and `start` the timer. During it,
  `split` as each goal is done, and change the list with `add` / `insert` / `edit` / `remove` (`set` would clear the
  timer). The API's address is in the gitignored `dev/goals.url`.
- Check what you can yourself first, by script (`docs/TESTING.md`: recipes for the remote, UI events, screenshots).
- Testing happens in game, by dark. Say exactly what to do and what they should see, and what to look for in
  `<user folder>/beamng.log` (lines tagged `beamngFlight`). Read the log yourself after a test.
- Commit after each logical unit of work that works (a feature, a fix, a docs pass), without waiting to be asked.
  Push after finishing an issue (dark, 2026-12-06: until the repo goes public and pushing needs more thought).
- Releases: two channels, both only when dark says so (`docs/RELEASING.md`). Dev builds (`X.Y.Z-dev.N`, GitHub
  pre-releases, for testers; Add-ons page doesn't install them): offer one after closing an issue that changes what
  players see, `tools/release.sh dev`. Stable releases (`X.Y.Z`, what players get): offer one when the dev builds
  have settled; draft the players' notes since the last stable release for dark to approve, `--dry-run` first, then
  the smoke test (`tools/smoke.py`, dark flies), then `tools/release.sh stable --notes-file FILE`.
