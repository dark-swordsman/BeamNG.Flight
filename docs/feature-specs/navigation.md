# Milestone 4: navigation and flight plans

A navigator (flight plan, active leg, sequencing), a flight plan page on the MFD, the route on the map, a course
deviation indicator on the PFD, and an autopilot NAV mode that follows the active leg. Issues #16 (flight plans),
#17 (CDI and NAV mode), #18 (route line).

Status: agreed with dark (2026-12-05).

Behaves like real units (AGENTS.md), in generic terms. Where we simplify, it says so.

## How real units do it (the model we follow)

- The **navigator** holds the flight plan (an ordered list of waypoints) and the **active leg** (from → to, magenta
  everywhere it's shown). Everything else (PFD, map, autopilot) reads the active leg; nothing reads the plan directly.
- **Direct-to** doesn't touch the autopilot. It makes a new active leg from the present position to the waypoint. If
  the waypoint is in the plan, the plan carries on after it; if not, the direct-to stands alone.
- The autopilot follows the active leg only in **NAV** mode (lateral mode coupled to the navigator). HDG mode flies
  the heading bug and nothing else. So the flow is: direct-to (or activate the plan), then press NAV once. Our HDG
  softkey on the DTO page (heading bug to the bearing) stays as a convenience, not the way to follow a leg.
- **Desired track (DTK)**: the great-circle course along the leg at the plane's position. **Cross-track (XTK)**: how
  far the plane is from the leg, left or right. NAV flies a *track*, not a heading, so it corrects for wind by itself.
- **Sequencing**: the next leg becomes active as the plane passes the "to" waypoint. Fly-by waypoints: the turn starts
  early by the turn's lead distance (radius x tan(half the course change)), so the plane rolls out on the next leg
  instead of overshooting.
- **CDI scaling** (full-scale deflection, the common GPS convention): en route 2 nm, terminal 1 nm (within 30 nm of
  the departure or destination airport), approach 0.3 nm (milestone 5). The scale shows next to the CDI (ENR / TERM /
  APR).
- **NAV capture** (#40, 2026-12-06): pressed within one dot of the leg, NAV is active at once; further off it is
  armed and HDG / ROL keeps flying until the plane closes on the leg within the turn's lead, then NAV takes over
  (docs/feature-specs/autopilot.md, "Modes in detail"). Once active it tracks the leg with an intercept angle of 30°
  per nm off it (at most 45°). Until 2026-12-06 NAV captured directly from anywhere.
- **End of the plan**: past the last waypoint, NAV keeps flying the last leg's track, and the navigator says so
  ("end of plan"). Real units don't loop a plan: to fly a square again the pilot activates the first leg or goes
  direct. For testing, SYS > DEBUG > Repeat flight plan wraps it: after the last waypoint the leg to the first, or for
  a closed plan (A B C D A, last within 100 m of first) the leg to the second.

## Pieces, in build order

1. **Navigator** (GE, `beamngFlight/nav.lua`): the plan, the active leg, DTK / XTK / distance / ETE per leg,
   sequencing with turn anticipation, CDI scale. Direct-to moves in here (from `direct.lua`). The flight state gets a
   small `nav` table each frame (active leg idents, DTK, XTK, distance, ETE, CDI scale, flags); the whole plan goes to
   the UI as its own event only when it changes.
2. **FPL page** (MFD): the waypoints in order with DTK, leg distance and ETE, the active leg marked with a magenta
   arrow. Softkeys: insert (by code: airport ident now; lat / lon; navaids later #20), delete, move up / down,
   activate the plan (from the leg nearest the plane), activate a leg, direct-to a waypoint, invert, clear. The
   wheel moves the cursor (like NRST).
3. **Route on the map**: the plan's legs (white), the active leg (magenta), waypoint symbols and names. Clicking the
   map to add a waypoint: later.
4. **CDI on the PFD**: a deviation bar with two dots each side under the heading tape, the DTK and the scale
   (ENR / TERM / APR); the DTK as a magenta mark on the heading tape. (Question below: or an HSI rose.)
5. **NAV mode** (autopilot): lateral mode NAV next to HDG and ROL. Target track = DTK + intercept angle from XTK,
   turned into a heading command through the current drift (heading - track), into the existing bank loop. Shown as
   NAV in the PFD's mode line. NAV without an active leg: refused with a message.
6. **Save and load plans**: JSON files in `<user folder>/settings/beamngFlight/plans/`, a catalog on the FPL page.

## Built so far (2026-12-05)

- `beamngFlight/nav.lua`: plan, active leg, DTK / XTK / distance / ETE, fly-by sequencing (lead = r tan(turn / 2), r
  at 25° bank), CDI scale ENR / TERM, end of plan. The active plan and leg are saved to
  `<user folder>/settings/beamngFlight/activeplan.json` on every change and restored on load. Flown offline at
  150 kt from 2 nm off: 45° intercept, captured, a 73° turn rolled out 0.04 nm off the next leg.
- Direct-to lives in the navigator (`direct.lua` finds the airport and hands it over); `state.dto` stays, filled from
  the active leg, so the old readers work. `state.nav` carries the numbers; the plan goes to the UI as
  `BeamNGFlightPlan` when it changes (and every 5 s).
- Autopilot NAV: target track = DTK + 30° per nm off the leg (at most 45°), flown against the ground track; NAV
  without a leg is refused, losing the leg falls back to ROL with a message. Key binding "Autopilot: NAV mode".
- PFD: NAV in the mode line, the lateral deviation scale low in the attitude area (two dots each side, magenta
  diamond, ENR / TERM), DTK as a magenta line on the heading tape, the active leg's line under it.
- MFD: FPL page (cursor by click or wheel; add by ident or lat / lon before the cursor or at the end; ACT LEG, DTO,
  DEL, ▲, ▼, INV, CLR with a second press to confirm), NRST's +FPL, the route on the map (legs, active leg magenta
  from its start, waypoints).

- Map pointer: a click picks a plan waypoint, an airport or a lat / lon (12 px, flashing label, readout with bearing /
  distance); the MAP softkeys act on it (DTO, +FPL, INS into the leg it lengthens least, INFO, DEL). Inserting right
  before the active waypoint makes it the active one (real units split the active leg).
- Catalog: the PLANS page lists saved plans (`<user folder>/settings/beamngFlight/plans/`, one JSON file each, the
  name inside); LOAD / INV (reversed) make one the active plan and activate the leg nearest ahead, SAVE (name, or
  first-last ident), DEL. Destructive keys ask for a second press. Loading never touches the autopilot (as real
  units: the pilot presses NAV).
- Little Navmap plans (#101, 2026-12-10): a `.lnmpln` file saved in the plans folder is listed on PLANS (tagged LNM,
  named after its file) and loads like ours; `beamngFlight/planfiles.lua` reads it (the game's XML parser) into our
  waypoints, kinds `airport`, `vor`, `ndb`, `fix`, `user`, at the file's positions: no nav database needed. Kept for
  later, unused: the cruise altitude (`cruiseFt`, with the plan) and each waypoint's planned altitude (`altFt`).
  Procedures and alternates are left out with a message. The catalog names its entries by file, so LOAD / DEL send
  the file; an unreadable file is listed with why. File names must be lowercase on Linux (QUIRKS). Other sources
  (SimBrief #100) add a reader to `planfiles.formats` returning the same shape. Live from Little Navmap: #136.
- GPX routes (2026-12-10, a stopgap: dark, "a backup extra feature that probably won't be supported in the long
  term"): Little Navmap's GPX export is the one with the procedure waypoints, so `planfiles.lua` reads GPX routes
  (`<rte>`, tagged GPX) too: SIDs / STARs / approaches flown as plain waypoints, no restrictions. Expected to go when
  procedures come from real data (#39). For Linux players, `extras/lnm-plans-to-beamng.py` copies `.lnmpln` and
  `.gpx` files in under lowercase names.

## Data

- Waypoint: `{ kind = 'airport' | 'user' | 'fix' | 'vor' | 'ndb', ident, name, lat, lon, elevFt, altFt }` (the last
  three kinds and `altFt` come from imported plans).
- A plan is a list of waypoints; legs are implied between neighbours.
- Lat / lon entry format: decimal degrees (`39.57N 104.85W` or `39.57,-104.85`); user waypoints get a name like
  `USR01`.

## Decided (dark, 2026-12-05)

- CDI: (a) a deviation bar under the heading tape now; (b) an HSI rose later. Longer term the PFD becomes a set of
  generic parts that a plane's profile can pick from (or add its own), so both can exist.
- NAV capture: direct capture first; arm-then-capture since 2026-12-06 (#40), as real units do.
- BeamNG.Earth's GPS route: ignored (it follows roads).
- Waypoints by clicking the map: in, after the FPL page works (real units let the map cursor make a user waypoint).
