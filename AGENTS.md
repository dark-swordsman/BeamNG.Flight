# Rules for agents

BeamNG.Flight is a BeamNG.drive mod that adds a flight-sim layer to plane mods: instruments, autopilot, navigation,
airports and flight plans, mainly over BeamNG.Earth's real-world terrain. The game's physics flies the plane (the plane
mod's jbeam aero). Where it can't match the real plane (thrust, drag; the aero model can't be changed), we correct it
as little as needed, from real data, each change logged in `docs/feature-specs/flight-model.md` (dark, 2026-12-10;
before that: "never write a flight model"). Where corrections live: #124.

## Before you start

- Before touching game, plane-mod or BeamNG.Earth code: read `docs/QUIRKS.md` (index) and its `docs/quirks/` files
  for that area. Before anything for one plane: its `lua/ge/extensions/beamngFlight/planes/<model>.md`.
- Changing how a plane flies (thrust, drag, lift, the air it sees), even in a local test copy: read
  `docs/feature-specs/flight-model.md` first; log the change, why and evidence in its decision log, same commit.
- Work is GitHub issues (`gh issue list`): a milestone per release version (`0.3.0`: what must be done before it), a
  label per roadmap area (`radios`, `autopilot`, ...; `later` = parked): one per issue, two only when it's both; no
  status labels or labels copying a milestone (they go stale). New work or a deferred idea → an issue; cite it in
  commits (`#12`), close when done. Docs hold specs and findings, issues what's left. Public issues are bugs only:
  others' ideas and plane requests go to Discussions (Ideas, Planes), and become an issue (linking it) when dark takes
  one on.
- Specs: `docs/feature-specs/`, one per feature, only when it needs one.
- Read the code you hook before writing the hook. Reference copies, read only: BeamNG.Earth in
  `<user folder>/mods/unpacked/beamng_earth/` (its launcher overwrites it each start), the game's `lua/` and `ui/` in
  `<game>` (install folder), plane mods as zips in `<user folder>/mods/repo/` (not ours). `<user folder>` = BeamNG's
  user folder (`mods/`, `settings/`, `beamng.log`). Real paths: `CLAUDE.local.md`.

## How the mod is built

- Repo root = mod root: only game folders (`lua/`, `scripts/`, `ui/`, …) ship; docs and tools stay out of the zip.
- Names: mod folder `beamng_flight`; GE extensions `beamngFlight_*` in `lua/ge/extensions/beamngFlight/`; vehicle
  extensions in `lua/vehicle/extensions/beamngFlight/`; UI apps `ui/modules/apps/BeamNGFlight*/`.
  `scripts/beamng_flight/modScript.lua` sets the GE extensions' unload mode to `manual`.
- Companion add-on (`companion/`): a program beside the game for what game Lua can't do (the internet); one module per
  part, packed into one file for release; rules in `docs/feature-specs/companion.md`.
- BeamNG.Earth: go through its API `beamngEarth_api` (versioned: `api.version()`, `api.has(name)`), not internals. An
  internal only where the API lacks it: name the exact function in a comment, check it exists before use.
- When BeamNG.Earth lacks something, does it in a way that doesn't suit flying, or does something unwanted, pick a
  route and note it on the issue (label `beamng-earth`): 1. do it ourselves (hook an internal, work around, build on
  the game's systems or other sources; a stopgap: hooks break); 2. a PR upstream (TecnaGamer/BeamNG.Earth), never by
  editing its files here; 3. ask them to expose something they have in the API; 4. ask for a new feature. The world
  (terrain, weather, traffic, airport data) is theirs → 2-4, with 1 meanwhile; flying and avionics are ours. 3 and 4
  aren't filed one by one: add the wish (or a tally line) in `docs/earth-api-wishlist/`; dark decides when to file.
- Plane-agnostic: use what every plane has (the vehicle object, `airplaneSurfaces`' electrics) before one mod's
  additions. Per-plane differences (control signs, own electrics) go in its profile, not through the code.
- Fail loudly: each part runs in `pcall`, checks its hook targets exist, and reports an error or `inactive` with a
  reason in the UI and the log. A broken part never breaks the others.
- Bounded loops: we run on the game's main thread, where `pcall` catches errors but not hangs. No recursion (tail
  calls too), `while` or `repeat` over game or user data without an iteration cap, unless each pass plainly moves
  toward the end (an index through a list); a hit cap logs an error and stops. (The navigator hung the game once, #47.)
- Hook, don't edit: never change BeamNG.Earth's, the game's or a plane mod's files; undo hooks when a part turns off.
- Testing changes to a plane mod (when dark asks, e.g. #115): only in a local unpacked copy in
  `<user folder>/mods/unpacked/`, the original zip moved outside `mods/`; never in this repo, never shared (many mods
  forbid redistributing changes). Mark each change `LOCAL TWEAK (BeamNG.Flight testing, dark, <date>):` with what,
  why and the author's original line; note the version flown in the plane's `planes/<model>.md` and flight files.
  `grep -rn 'LOCAL TWEAK'` lists them.
- Behave like real avionics: before designing a feature (modes, buttons, what couples to what), check how real units
  generally do it and follow that, generically (no product names or one maker's layout); note deliberate differences
  and why. Check real documentation (pilot's guides, flight manual supplements, FAA handbooks, rules), not memory;
  cite it in `docs/references/`. Prefer cheap choices now that set up realism later; function first, polish later.
- The sim is the world: anything derived from the flight (ETA, timers, departure time, fuel, logs) uses game time and
  the game's clock (stoppable, pausable, slowed, set anywhere); real time is only a display option. "Local" = the
  sim's place and time zone, not the computer's.
- Every connection is listed: adding or changing a network or local connection (companion sources, its port, what is
  sent) updates `docs/guide/data.md` in the same commit.
- Keep it small: the simplest thing that works; no settings, options or abstractions until a second user needs them.

## Knowledge

- References: the real documentation a feature rests on → `docs/references/<topic>.md`, one per topic: title,
  number / edition, where to get it, what we took (section, page). Mark secondary sources (forums, sim wikis); prefer
  primary. Specs and code cite these files. Product names are fine there; the design stays generic. Links only.
- A user-preference value (sizes, steps, timings, units): one named default (e.g. the UI's `SETTINGS`), listed in
  `docs/SETTINGS.md`.
- No personal information in tracked files: no machine paths, names, emails, machine details. Write `<game>` /
  `<user folder>`; machine specifics go in the gitignored `CLAUDE.local.md`.
- Non-obvious findings about BeamNG, its Lua/UI, plane mods in general or BeamNG.Earth → a dated line in the topic's
  `docs/quirks/` file; about one plane mod → `lua/ge/extensions/beamngFlight/planes/<model>.md` (not released). Flight
  test data (what was flown, results, changes after, the autopilot trace) → `planes/<model>/YYYY-MM-DD-flight-N.md`,
  one per session, Markdown only (the release leaves out `.md`).
- Comments explain why, above all where behaviour depends on someone else's code.
- Every feature explains itself where it lives, for someone who hasn't read the specs: a short plain comment on what
  it does and how it behaves (e.g. how a mode arms, captures and hands over), terms spelled out once, citing its
  `docs/references/` file when it follows real units. Write it with the feature; add it to older code you touch.
- Code tags: what isn't worth an issue yet → a tagged comment where it would change the code (`-- TAG:` Lua,
  `// TAG:` JS; `grep -rnE '(LATER|PERFORMANCE):' lua ui dev`); promote it to an issue when it becomes real work.
  Tags (add one here before using it): `LATER:` an improvement (a better way, a known limit, automating something
  manual); `PERFORMANCE:` a known cost: what, when it would matter, the cheaper way.

## Keeping these files lean

Everything loaded at session start (this file, `CLAUDE.local.md`, the memory index) costs context in every session,
and long reference docs cost a read each time. Budgets: this file ~130 lines, `CLAUDE.local.md` ~80, a `docs/quirks/`
file ~150 (then split it). Trim at the end of a working day (with the end-of-session notes before a chat is cleared)
or when a file is over budget:

- One fact, one place: delete copies across these files, memory and docs; keep the one that loads where it's needed.
- Delete what's done or stale: history is in git, state in issues and `docs/ROADMAP.md`.
- Compress to the key: the rule, when it applies, its why in a clause, the issue that taught it. Cut examples and
  wording that don't change what an agent does; keep the ones that do.
- Move what only one kind of task needs out of the start-up files into that task's doc, leaving a pointer.
- The test: would a fresh agent act the same, without searching, from the trimmed text alone? Dropping a rule or its
  why needs dark's OK.

## Testing and releases

- Crash reports: only when dark asks or you notice a crash. One folder per crash in gitignored `crash-reports/`, named
  by crash time `YYYY-MM-DD-HH-MM-SS`: a `summary.md` (versions, what was happening, verdict, findings and how) and
  other files only when they add something (log tail, crashing stack, the minidump from
  `<user folder>/temp/crashReports/`). Linux core dumps: `coredumpctl list` / `info <pid>`; never copy the core.
- Development: the repo is symlinked as `<user folder>/mods/unpacked/beamng_flight`. Reload our GE and vehicle code
  yourself after any Lua change, without asking, even mid-flight (the autopilot resumes; dark, 2026-12-05):
  `python3 dev/remote.py reload beamngFlight_core`. UI files reload themselves on save: no UI reload or F5 (only if a
  change doesn't show). Ctrl+L reloads all GE Lua, much of BeamNG.Earth too (slow): only when a reload isn't enough.
  When dark reloads by hand, point them at Mod Dev Tools.
- Dev tools: `dev/beamng_flight_dev/`, a development-only mod (linked as `<user folder>/mods/unpacked/beamng_flight_dev`,
  never released); usage in `docs/TESTING.md`. The "Mod Dev Tools" app reloads single extensions and has test switches
  (infinite fuel, autopilot trace, cabin filter, BeamNG.Earth CPUs via `dev/cpucap.py`, which `dev/earth.sh` starts
  with BeamNG.Earth). Flight recorder `beamngFlightDev_recorder` (charts at `/flight`, summaries `dev/flightlog.py`);
  test pilot `beamngFlightDev_testpilot` flies scripted plans (`dev/testplans/`) through our autopilot without dark;
  debug page `http://127.0.0.1:51918/` (`/state.json` for scripts); `dev/remote.py` (UDP, 127.0.0.1) reloads our code
  and queries the game (`lua '<GE Lua>'`, `vlua '<vehicle Lua>'` for the player's vehicle).
- Stream goals, while OBS runs (`dev/goals.py`, commands in its docstring; address in gitignored `dev/goals.url`): the
  first tool call of each issue or task, before reading anything: `title` (the issue with its name, no project name:
  "#46: SPD without the autopilot"), `set` its steps and tests as short goals, `start`. Then `split` as each is done;
  change the list with `add` / `insert` / `edit` / `remove` (`set` clears the timer).
- Check what you can yourself first, by script (`docs/TESTING.md`: remote, UI events, screenshots).
- Testing in game is dark's: say exactly what to do, what they should see, and what to look for in
  `<user folder>/beamng.log` (lines tagged `beamngFlight`). Read the log yourself afterwards.
- Commit after each logical unit that works (a feature, a fix, a docs pass), unasked. Push after finishing an issue
  (dark, 2026-12-06, until the repo goes public).
- Releases, two channels, only when dark says (`docs/RELEASING.md`). Dev builds (`X.Y.Z-dev.N`, GitHub pre-releases
  for testers; the Add-ons page skips them): offer one after closing an issue that changes what players see,
  `tools/release.sh dev`. Stable (`X.Y.Z`): offer one once dev builds settle; draft the players' notes since the last
  stable for dark to approve, `--dry-run` first, then the smoke test (`tools/smoke.py`, dark flies), then
  `tools/release.sh stable --notes-file FILE`.
