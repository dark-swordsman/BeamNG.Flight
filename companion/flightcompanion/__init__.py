"""BeamNG.Flight companion: a program beside the game for what the game's Lua can't do (reach the internet).

A BeamNG.Earth companion add-on (docs/feature-specs/companion.md, #107): installed and started from BeamNG.Earth's
Add-ons page and run by BeamNG.Earth's own Python (standard library only). BeamNG.Flight's game code connects to it on
127.0.0.1 and they talk in JSON lines (one object per line, "t" its type).

The source is one module per part (this package); tools/build_companion.py packs them into the single file
BeamNG.Earth installs (beamng-flight-companion.py). During development run it unpacked: python3 companion/run.py.

- common.py   the version, the port, the log
- link.py     the game's connection: hello, messages in and out
- service.py  what every feature (a service) is, and the guard that keeps one failing service from stopping the rest
- metar.py    real METARs around the plane, from aviationweather.gov
- network.py  the flight network: this player's link to a BeamNG.Flight server (UDP)
- main.py     the services list and the server
"""
