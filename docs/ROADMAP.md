# Roadmap

Agreed with dark on 2026-12-04. Each roadmap item ends with an in-game test and a commit; it gets a spec in
`docs/feature-specs/` when it starts.

Open work: GitHub issues, a label per roadmap item below (`radios`, `systems`, ...; `later` for parked). GitHub
milestones are release versions (since 2026-12-10, `RELEASING.md`), not these items; a big feature is a parent issue
with sub-issues (AGENTS.md).

## Up next

The agreed order (dark); take the top one, drop it when closed.

0. Release 0.3.0 (#144, milestone `0.3.0`; dark, 2026-12-16: focus here so players can enjoy it): #130
   the 737 patch for players (waiting on its author's permission), a bare-bones RADIO page (first part of #99), joining a Flight
   server from the SYS page, #157 server binaries in releases, radio and network steps in the smoke test; then the
   release. (#151 network, #155 voice, #156 Go server, #117 rebase VS spike, #137 737 FLC
   done.)
1. After 0.3.0, milestone `0.4.0`: what ATC needs on the flight network, parent #163 (#164 callsign and type, #165
   motion, #166 transponder, #167 freshness); each starts with research gone through with dark. Goals #152.

2. The 737-100 (dark, 2026-12-10, while flying it). #115 done (realistic thrust, drag x0.4 in dark's local copy;
   docs/feature-specs/flight-model.md). #122 autopilot retune and #128 speed-scaled heading law done 2026-12-10 with
   the test pilot (#123; `dev/testplans/737-steps.json`, `737-lowspeed.json`; planes/737_100/2026-12-10-flight-4.md).
   Still open: #113 (finish the profile), #127 SPD on engine speed (N1) then retune, #129 fuel has no weight. #126
   posted on BeamNG's forum, waiting for their answer. #124 (drag shape) parked until BeamNG fixes its thin air
   (decision 5 in flight-model.md); #125 shared physics levers with it. #4 yaw damper (YD) done 2026-12-10; rudder
   trim is #132.
3. Proper flight plans, and what they need (dark, 2026-12-10: the next focus after #4; one step per chat). #101
   Little Navmap plan import done 2026-12-10 (`.lnmpln` and, as a stopgap for procedures, GPX; the Linux copier
   `extras/lnm-plans-to-beamng.py`). Next, order to weigh with dark: #100 SimBrief (same importer,
   `planfiles.formats`), waypoints and fixes (#39 nav data), SIDs, STARs, coded departure routes and other procedure
   / route data (no issue yet), #54 FMS vertical. Later: #136 the plan live from Little Navmap, #138 the plane on
   its map. Also filed: #137 the 737's FLC oscillates (bug; check #117 first), #135 dev branch and CI,
   #139 line up on a runway from the game (basic #103; dark feels the need now).
4. Back to milestone 5: #99 radio panel UI, #98 NAV reception; #104 path-loss reception, #103 start / map interface.
   (#106 and #111 done 2026-12-09: the frame scheduler with pacing, and the background work on it; how to write a
   job: ARCHITECTURE.md "Frame time". #61 ATIS done 2026-12-09; #108 voice quality on real messages, later.)

Deferred: #85 / #86 / #87 (layout rename, instrument places per UI layout, dragging the instruments: after 0.2.0,
dark's call); #60 beacon, until we know how to get data from external APIs (Lua can't; an external program or
BeamNG.Earth's server). #112 a performance pass on BeamNG.Earth for low, fast flight (later, dark).

Releases: dev builds and stable releases since v0.1.0, `RELEASING.md`; v0.2.0 out 2026-12-08 (#82). Status: 1 to 4 and 3b done (2026-12-08). Items 5 to 12 set with dark (2026-12-08), to be adjusted as we dig in;
their issues carry the area labels since 2026-12-10.

1. **Instruments.** One primary flight display: airspeed, altitude, vertical speed, heading, attitude (with slip,
   angle of attack and g). Works on the Strato HMX 920 first, any `airplaneSurfaces` plane in principle. Knots, feet,
   feet per minute. Spec: `feature-specs/instruments.md`.
2. **Basic autopilot.** Wing leveler, then heading, altitude and vertical-speed holds. Per-plane control signs (plane
   profiles). Auto-throttle later.
3. **Airports.** Get OurAirports' airports and runways into the game; nearest airports; direct-to with bearing,
   distance and ETA; runway markers in the world.
3b. **Nav unit (MFD).** Done (2026-12-04). Port the UI to Vue 3, then a multi-function display top right: moving map, nearest airports,
   direct-to, airport info; day / night themes from one style model. Spec: `feature-specs/nav-unit.md`.
4. **Navigation and flight plans.** Waypoints (airports or lat / lon); course deviation indicator; an autopilot mode
   that follows the plan along great-circle legs; our own route line (BeamNG.Earth's GPS plans on roads only).
5. **Radios and nav data.** ATIS first: a COM radio's state (active / standby), airport frequencies, a text
   broadcast from the weather. Then the radio layer (#48): NAV radios, VOR / ILS / NDB / DME reception, navaids, fixes
   and airways (#39), shipped like the airport data.
6. **Approaches.** A synthetic 3° glide path to any runway end; approach mode, coupling to an ILS from 5 too; maybe
   autoland.
7. **Systems.** Engine and systems display (engines, fuel, electrical, flaps / gear / trim / surfaces, #36), the plane
   functions panel (#26), one alert list (#35), fuel planning. More complex systems per aircraft class later (#51).
8. **Autopilot refinements.** Rudder / yaw damper, auto-trim, per-plane fixes, default keys, flight director.
9. **Charts and airports.** Charts drawn from data (#93), airport beacon, lights fixes.
10. **Flight plans, vertical.** Altitude constraints, VNAV, managed speed (#54).
11. **Weather.** Wind on the PFD, BeamNG.Earth's weather steps, weather on the map.
12. **Traffic and ATC.** Traffic targets and alerts (#34), ATC and voice (#49).

Alongside, in no fixed order: **Player UI** (settings, key bindings, layouts, units) and **Dev and quality** (testing,
CI, performance, code structure). **Later**: not scheduled (flight model idea, logbook, other maps, aircraft classes,
the ideas list #50).

Throughout: keep systems swappable (`docs/ARCHITECTURE.md`), so a change in BeamNG, BeamNG.Earth or a plane mod, or a
better way of getting a value, touches one module.
