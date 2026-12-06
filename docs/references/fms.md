# Flight management (FMS / FMC): references

What a real flight management system does and how it connects to the autopilot and auto-throttle, to place our
navigator (`beamngFlight/nav.lua`) and plan what comes next. Checked 2026-12-06. Document keys as in
`docs/references/autopilot.md` ([AC-25.1329], [FAA-AAH], [G1000-PG]).

## What we took

What an FMS is
- An area navigation system with multi-waypoint lateral (LNAV) and vertical (VNAV) capability, data entry, a
  database of routes and procedures, and navigation readouts. It gives the autopilot guidance commands for
  navigation and speed control when the autopilot is in the matching modes (LNAV, VNAV). [AC-25.1329] appendix B,
  definitions ("Flight Management System"). The FMC is its computer; airliners enter data on a CDU (keyboard and
  screen), GA units on the navigator's pages (flight plan page and knobs).

The split between FMS and autopilot
- The autopilot (the AC's "flight guidance system") does **not** do flight planning or build the path and speed
  profiles tied to waypoints: that's the FMS. The autopilot holds the interface that executes the FMS's path and speed
  commands. [AC-25.1329] section 19.c, p. 7-8.
- The FMS gives "targets for LNAV and VNAV in the form of steering orders"; the autopilot closes the inner loops.
  Conflicts between the FMS's commands and the autopilot's own limits (bank, pitch) must be handled, or they cause
  mode switching and discontinuities. [AC-25.1329] section 77, p. 56-57.
- LNAV: the autopilot acquires and keeps the FMS's lateral path; off the path, it arms and engages where the path
  can be acquired smoothly. [AC-25.1329] section 63.c, p. 46. (Our NAV, #40.)
- VNAV: the same for the FMS's vertical path: arm, then capture where it can be acquired smoothly; the deviation from
  the path shown on the PFD (or similar). In a VNAV climb or descent the auto-throttle keeps the thrust setting; when
  levelling, the target speed. [AC-25.1329] section 64.i, p. 49.
- GA: a following-the-route NAV mode gives lateral guidance only; the pilot handles the vertical path.
  [FAA-AAH] p. 4-5. Some GA units add VNAV for descents only: altitude constraints at flight plan waypoints build a
  descent profile; VNV arms the path (VPTH) and the target altitudes (ALTV); no targets are captured in a climb; past
  the last constrained waypoint it goes to ALT. [G1000-PG] p. 422-423.
