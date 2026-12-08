# Open a web page for an add-on

Theme: world. Kind: API. State: noted.

**Wanted:** `api.openPage(url)` → opens the address in the player's browser through BeamNG.Earth's server, as it does
for its own pages (`beamngEarth_core.openPage`: the game's `openWebBrowser` refuses github.com and does nothing on
native Linux, docs/QUIRKS.md). Limited to an allow-list the add-on registers (its repository, say), returns false
without a server. `has('openPage')`. Any add-on could link its docs, releases page or a pre-filled bug report.

**Meanwhile:** nothing; we show addresses as text. Their reporter (`report.lua`, `issuefmt.lua`) is the model for an
in-game bug report of ours: a key captures the moment (screenshot, versions, state, log lines), saves a folder with a
ready-to-paste `issue.md`, and builds a pre-filled `/issues/new?title=&labels=&body=` link (body cut to stay under
~7000 characters, ~2000 on Windows). Without this call ours would stop at "Open folder" (`Engine.Platform.exploreFolder`)
and the player pastes `issue.md` into the bug form. Not planned yet (dark, 2026-12-07).

**Tally:**
- 2026-12-07, #75: the HELP page's links to the guide on GitHub; an in-game bug report (idea, after #70).

**Others asking:** none seen.
