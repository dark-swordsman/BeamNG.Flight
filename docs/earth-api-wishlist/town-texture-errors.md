# Town texture load errors flooding the log

Theme: world. Kind: behaviour. State: noted.

**Wanted:** no `Failed to create resource` errors for BeamNG.Earth's generated town textures. In a long flight the
game logs, again and again, `|E|assign| Failed to create resource: /TEMP/BEAMNGEARTH/<session>/TOWNIN_US_<id>.DDS`
(and `TOWNOUT_US_<id>.DDS`, once a `FAR_….DDS`): about 1900 lines in 1 h 48 min of cruise (2026-12-06, BeamNG.Earth
1.11.1), up to ~280 for one town. The files exist; they seem to be rewritten each time a town is reloaded (fresh
timestamps), and the errors follow `Importing COLLADA: townout_us_<id>.dae`, so likely a race: the game loads the
texture while it is being written or replaced. Unconfirmed; whether anything shows (towns briefly untextured) is
unknown. Any add-on benefits: the game keeps at most 15000 log lines and drops older ones when it hits the cap
(docs/QUIRKS.md), so this noise pushes out everyone's log history, crash context included.

**Meanwhile:** nothing on our side; our own log output was cut down (Mod Dev Tools "Autopilot trace" switch).

**Tally:**
- 2026-12-06, soak test (no issue): log lines lost to the 15000-line cap; these errors were the largest source
  after our autopilot trace.

**Others asking:** none found yet.
