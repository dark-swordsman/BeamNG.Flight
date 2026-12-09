<!-- Put at the top of every release's notes by tools/release.sh, until BeamNG.Earth can install a mod and its companion together (TecnaGamer/BeamNG.Earth#1679): then delete this file (docs/RELEASING.md). -->
## ⚠ The companion has to be installed separately

The METARs come from the **BeamNG.Flight companion**, a small Python program that BeamNG.Earth runs beside the game (it fetches the reports from aviationweather.gov; what it sends is in the guide's data chapter). Until BeamNG.Earth can install a mod and its companion together (TecnaGamer/BeamNG.Earth#1679), it has to be added by hand. Without it, the radio works but every station says "weather not available".

1. Download `beamng-flight-companion.py` from this release's files and keep it somewhere permanent.
2. In BeamNG.Earth's data folder (the folder with its `app.json`; on Linux `~/.cache/beamng-earth/`), create `addons/local.json`:
   ```json
   { "format": 1, "addons": [ {
     "id": "beamng-flight-companion", "name": "BeamNG.Flight companion", "author": "dark-swordsman",
     "repo": "dark-swordsman/BeamNG.Flight", "kind": "companion", "licence": "MIT",
     "asset": "^beamng-flight-companion\\.py$",
     "local": { "file": "FULL PATH TO beamng-flight-companion.py", "tag": "dev" },
     "run": { "args": [], "port": 51930 } } ] }
   ```
   (on Windows, write the path with `\\` or `/`.)

   **Tested on Linux only**: the companion (and the mod) have never been run on Windows, and where BeamNG.Earth keeps
   its data folder there is unconfirmed. If you try it on Windows, please say how it went.
3. Restart BeamNG.Earth, open its Add-ons page and press **Start** on "BeamNG.Flight companion".

