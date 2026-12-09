# Roadmap

Agreed with dark on 2026-12-04. Each milestone ends with an in-game test and a commit; a milestone gets a spec in
`docs/feature-specs/` when it starts.

Open work: GitHub issues, one milestone per roadmap item below (plus "Later").

## Up next

The agreed order (dark); take the top one, drop it when closed.

1. The 0.2.0 release (#82: notes there, dry run, full smoke test; the smoke test now checks the fresh layout and
   Getting Started, #84)
2. Milestone pass (dark, 2026-12-08; a fresh session): sort "Later" and the unassigned issues into new milestones by
   what most flight sims have (radios and ATIS, ILS and approaches, flight plans and navigation data, charts, airport
   features, schedules, ATC, traffic, systems...), checked against real avionics docs; agree them with dark, then
   update this file and GitHub's milestones.
3. #61 ATIS (first radio function)
4. #4 rudder / yaw damper

Deferred: #85 / #86 / #87 (layout rename, instrument places per UI layout, dragging the instruments: after 0.2.0,
dark's call); #60 beacon, until we know how to get data from external APIs (Lua can't; an external program or
BeamNG.Earth's server).

Releases: dev builds and stable releases since v0.1.0, `RELEASING.md`. Status: 1 to 4 and 3b done (milestones closed 2026-12-08); 5 (approaches) not started.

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
