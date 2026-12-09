# One repository for a mod and its companion

Theme: add-ons. Kind: behaviour. State: drafted 2026-12-09, for dark to file (dark posts it himself).

**Wanted:** "Add from GitHub" (and the lists) to take a game mod and its companion from one repository, as one add-on whose release has a `.zip`
and a `.py`. Today it makes one entry per repository and a `.zip` wins (`server/addons.py`, `add_repo`), so a mod
that needs a helper program must ship it from a second repository (Earth Bus Routes does: their #1194). Draft below.

**Meanwhile:** the companion is for testers through the local list (docs/feature-specs/companion.md, "Distribution").

**Tally:**
- 2026-12-09, #107: our companion (METARs for the ATIS) ships in the same release as the mod.

**Others asking:** Earth Bus Routes (TecnaGamer/BeamNG.Earth #1194, BeamNG.Earth-data PR #9) uses two repositories
for the same reason.

## Draft issue (form "Idea / suggestion")

Title: `[Idea / suggestion] Add from GitHub: a mod and its companion from one repository`

The text dark is posting (2026-12-09, one entry with both parts, dark's choice over two entries): what / why (dark's
words), the proposal (an optional `companion` part on a `beamng-mod` entry, in every list; Add from GitHub fills it in,
opt-in through `beamngEarth_addon.json`; one card with a "Program beside the game" section; mod and program updated
together from one release, removed together), a separate decision for the program (said before adding, its own
Install and a warning-style notice, never installed with the mod), smaller points (a way for a mod to ask whether its
program runs; docs/ADDONS.md's missing Add from GitHub section). Full text in the chat of 2026-12-09; the posted issue
is the record once filed (link it here).
