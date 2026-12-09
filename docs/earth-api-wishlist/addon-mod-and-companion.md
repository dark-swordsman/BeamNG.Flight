# One repository for a mod and its companion

Theme: add-ons. Kind: behaviour. State: drafted 2026-12-09, for dark to file (dark posts it himself).

**Wanted:** "Add from GitHub" to add both a game mod and a companion from one repository whose release has a `.zip`
and a `.py`. Today it makes one entry per repository and a `.zip` wins (`server/addons.py`, `add_repo`), so a mod
that needs a helper program must ship it from a second repository (Earth Bus Routes does: their #1194). Draft below.

**Meanwhile:** the companion is for testers through the local list (docs/feature-specs/companion.md, "Distribution").

**Tally:**
- 2026-12-09, #107: our companion (METARs for the ATIS) ships in the same release as the mod.

**Others asking:** Earth Bus Routes (TecnaGamer/BeamNG.Earth #1194, BeamNG.Earth-data PR #9) uses two repositories
for the same reason.

## Draft issue (form "Idea / suggestion")

Title: `[Idea / suggestion] Add from GitHub: a mod and its companion from one repository`

Your idea:

> **What:** let "Add from GitHub" add a game mod *and* its companion when one repository's release carries both a
> `.zip` and a `.py`.
>
> **Why:** a mod whose Lua needs a program beside the game (anything online: game Lua can only reach 127.0.0.1) is one
> project with two files. Today `add_repo` (`server/addons.py`) writes one entry per repository and picks the kind
> from the newest stable release: any `.zip` makes it a game mod, so the `.py` is never offered. The only way out is
> a second repository just to hold the `.py`, which is what Earth Bus Routes does (#1194: the mod and its data
> service, two repos and two entries) and what BeamNG.Flight would have to do for its companion (METAR weather for its
> ATIS radio). The two halves are released together and speak a versioned protocol, so splitting the releases across
> repos is only friction for authors and players (two pastes, two update channels that can drift apart).
>
> **Proposed:** when the release has both a `.zip` and a `.py`, `add_repo` adds two entries for the repository: the
> mod as now, and a companion with its own id (e.g. `<id>-companion`, named "<name> companion"). Everything after
> that already works per id: the curated and local lists key entries by id (two entries may name one repo, as a
> local list can do today), and Install / Start / Remove / forget act on one id.
>
> To keep a repository that happens to attach some other `.py` (a build script) from getting a runnable entry, the
> companion half could be opt-in through the `beamngEarth_addon.json` the repository already may have, e.g.:
>
> ```json
> {"companion": {"asset": "^my-helper\\.py$", "run": {"args": [], "port": 47630}}}
> ```
>
> (or by default, with the manifest only choosing among several `.py` files: your call).
>
> **A separate decision for the program.** A companion is a different kind of risk from a mod: it runs on the PC
> outside the game, with the player's full access (files, network, other programs). The install notice already says
> so in one sentence, among the others. With two halves coming from one paste, I'd make the program its own choice:
> - When a pasted repository includes a program, say so before it's added ("this repository includes a program that
>   runs beside the game"), so the player knows what they're adding.
> - Never install or start the companion together with the mod: it gets its own Install, with its own notice.
> - Make that notice stand apart from the mod's (a warning style, its own short text: "This installs a program that
>   runs on your computer outside the game. It can read and change your files and use the network, like any program
>   you run. Install it only if you trust its author."), and for an added (unlisted) repository perhaps a second step,
>   like a checkbox.
>
> Smaller points around it:
> - After adding, the page could open the mod's card and say that its companion was added too.
> - `add_repo` currently replaces every local entry of the repository with the new one
>   (`[a for a in doc["addons"] if a["repo"] != repo] + [raw]`): it would keep both.
> - docs/ADDONS.md has no section on Add from GitHub yet, and its registry section still says there is no "paste any
>   URL"; this would be a good moment to add it.
>
> Happy to help test it with BeamNG.Flight's release (a mod zip and a companion `.py` in one release).

Location: (leave empty)

Screenshots or references: links to `server/addons.py` (`add_repo`), #1194, and BeamNG.Earth-data PR #9.
