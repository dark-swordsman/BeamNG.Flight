# Roadmap

Agreed with dark on 2026-12-04. Each milestone ends with an in-game test and a commit; a milestone gets a spec in
`docs/feature-specs/` when it starts.

Open work: GitHub issues, one milestone per roadmap item below (plus "Later").

## Up next

The agreed order (dark); take the top one, drop it when closed.

1. Onboarding milestone (making the mod usable by others, 2026-12-06): on-screen hints #66 (waiting on dark's
   check), app icon #10, test off BeamNG.Earth #12, profile from another mod folder #73; then the movable layout #9
   (edit mode inside our app). Later: guide links from the game #75, the guide in the game #76, wiki mirror #69,
   Discussions #70.
2. #59 approach lights, REIL, sequenced flashers
3. #60 beacon
4. #61 ATIS (first radio function)
5. #4 rudder / yaw damper

No versions or releases until the mod is usable: the first release comes when it does what it's supposed to and
feels like it makes sense (dark decides). Status: 1, 2 and 3b done (2026-12-04), 3 started (spec: `feature-specs/airports.md`; runway markers wait until after 3b).

1. **Instruments.** One primary flight display: airspeed, altitude, vertical speed, heading, attitude (with slip,
   angle of attack and g). Works on the Strato HMX-105 first, any `airplaneSurfaces` plane in principle. Knots, feet,
   feet per minute. Spec: `feature-specs/instruments.md`.
2. **Basic autopilot.** Wing leveler, then heading, altitude and vertical-speed holds. Per-plane control signs (plane
   profiles). Auto-throttle later.
3. **Airports.** Get OurAirports' airports and runways into the game; nearest airports; direct-to with bearing,
   distance and ETA; runway markers in the world.
3b. **Nav unit (MFD).** Done (2026-12-04). Port the UI to Vue 3, then a multi-function display top right: moving map, nearest airports,
   direct-to, airport info; day / night themes from one style model. Spec: `feature-specs/nav-unit.md`.
4. **Navigation and flight plans.** Waypoints (airports or lat / lon); course deviation indicator; an autopilot mode
   that follows the plan along great-circle legs; our own route line (BeamNG.Earth's GPS plans on roads only).
5. **Approaches.** A synthetic 3° glide path to any runway end; approach mode; maybe autoland.
6. **Later.** Settings panel (`docs/SETTINGS.md` lists what goes in it); editable instrument layout (move / resize the PFD and
   panels inside the full-screen app); Navaids (OurAirports `navaids.csv`), fuel planning, flight logging, metric units. Long term: a radio layer
   (COM / NAV radios, VOR / ILS / NDB reception, #48), ATC and voice (#49), more from other sims (#50), avionics themes and logic per aircraft with GA / airliner /
   other defaults (#51).

Throughout: keep systems swappable (`docs/ARCHITECTURE.md`), so a change in BeamNG, BeamNG.Earth or a plane mod, or a
better way of getting a value, touches one module.
