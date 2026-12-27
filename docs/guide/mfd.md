# The MFD

The multi-function display (MFD), top right, is the navigation unit. It works like the moving-map units in real
small planes:

- **Page tabs** along the top: click one, or scroll over them. Messages such as "no airport XYZ" show at the right of
  the tabs for a few seconds.
- **Data bar** under them: four numbers you pick on [SYS](#sys) (ground speed, desired track, track and time to the
  waypoint by default) and the clock. Hover over one to see what it is.
- **The page** itself.
- **Five softkeys** along the bottom. What each one does depends on the page, and a dim key does nothing right now.

Actions that can't be undone (clearing the plan, overwriting or deleting a saved plan) ask for a second press: the
key shows **SURE?** for a few seconds.

The day and night colours follow the game's time of day; you can fix one on SYS.

Navigation, airports, the map's base layers and the radar altimeter all need BeamNG.Earth.

## MAP

A moving map centred on the plane: airports and runways, the flight plan's route (the active leg in magenta), and a
track vector showing where you'll be in a minute.

- **Scroll** over the map, or press **RNG −** / **RNG +**, to change the range (1 to 200 nm from the plane to the
  nearer edge).
- **TRK UP / NORTH UP**: turns the map so your track points up, or keeps north up.
- **HELI**: shows heliports too.
- **MAP** opens the layer keys:
  - **TOPO**: a topographic base map, from BeamNG.Earth.
  - **SAT**: a satellite base map, from BeamNG.Earth.
  - **TERRAIN**: shading for high ground. Red is above you or less than 100 ft below; yellow is 100 to 1000 ft below.
  - **TRK**: the track vector's length (off, 30 s to 20 min).
  - **BACK**: returns to the main map keys.

**Click the map to pick something:** a flight plan waypoint, else an airport, else the point you clicked (as a
latitude / longitude). Its bearing and distance show at the bottom, and the softkeys act on it:

- **DTO**: direct to it.
- **+FPL**: add it to the end of the flight plan.
- **INS**: insert it into the plan where it adds the least distance.
- **INFO**: the airport's details.
- **CLR**: drop the pick (a right-click does too).

On a flight plan waypoint the keys are **DTO**, **ACT LEG** (fly the leg to it), **DEL**, **INFO** and **CLR**.

## FPL

The active flight plan: its waypoints in order, with each leg's course (DTK) and distance, and the total. A magenta
arrow marks the waypoint you're flying to.

- **Add a waypoint:** type in the box at the bottom and press Enter. It accepts an airport ident (ICAO or IATA code)
  or a latitude / longitude such as `39.57N 104.85W`. It goes before the cursor (the highlighted row; click a row or
  scroll), or at the end when the cursor is on the "end of plan" row.
- **ACT LEG**: makes the leg to the cursor's waypoint the active one.
- **DTO**: direct to the cursor's waypoint. The plan carries on after it.
- **DEL**: removes the cursor's waypoint.
- **▲ ▼**: move the cursor's waypoint up or down.
- **INV**: reverses the plan.
- **CLR**: clears the plan (press twice).

The plan is flown along great circles. It moves on to the next leg by itself, a little before each waypoint so the
turn joins the next leg. With the autopilot in [NAV](autopilot.md#nav), the autopilot follows it. The active plan is
kept across game restarts.

## PLANS

Saved flight plans, kept across game restarts.

- **SAVE**: saves the active plan under the name in the box. With the box empty, the name is the first and last
  waypoint (e.g. `KBJC-KAPA`). Saving over an existing name asks twice.
- **LOAD**: makes the highlighted plan the active one (asks twice if it would replace a plan).
- **INV**: loads it reversed, for the way back.
- **DEL**: deletes it (press twice).

### Little Navmap plans

Flight plans made in [Little Navmap](https://albar965.github.io/littlenavmap.html) load here too. In Little Navmap,
save the plan with File, Save Flight Plan as LNMPLN, into the plans folder in BeamNG's user folder:
`settings/beamngflight/plans/`. (Little Navmap's Multiexport can also write it there each time you save: point its
"Little Navmap native flight plan format" export at that folder.) It shows in the list marked **LNM**, under its file name, and loads like any saved
plan. Save it again in Little Navmap and the new version loads next time; the file itself is never changed.

- **On Linux, name the file in lowercase** (e.g. `kykm-cylw.lnmpln`). The game can't open a file with capital letters
  in its name there (a known limit of BeamNG on Linux): it shows in the list as "unreadable" with that reason. Or
  let a script do it: [lnm-plans-to-beamng.py](https://github.com/dark-swordsman/BeamNG.Flight/blob/main/extras/lnm-plans-to-beamng.py)
  (Python 3) copies the plans (and GPX exports, also from folders inside it) from Little Navmap's own folder (`~/Documents/Little Navmap Files/Flight Plans` unless
  you give `--from`) into the plans folder under lowercase names, leaving yours as they are. Run it once after
  saving, or keep `python3 lnm-plans-to-beamng.py --watch` running and every plan you save shows up on PLANS. Not
  needed on Windows.
- The route loads with every waypoint (airports, VORs, NDBs, named fixes and user points) at the position Little
  Navmap gave it. **Departure and arrival procedures** (SID, STAR, approach) and **alternates** are left out for now:
  a message says which. Fly them by hand, or add their waypoints in Little Navmap.
- The plan's cruise altitude and the altitudes at each waypoint are kept, for later: nothing uses them yet.
- **To fly the procedures now (a stopgap that may go away later):** in Little Navmap, also export the plan as GPX
  (File, Export Flight Plan as GPX) into the same folder. GPX is the one export that includes the SID, STAR and
  approach waypoints. It shows on PLANS marked **GPX** and flies them as plain waypoints: no altitude or speed
  restrictions, holds or arcs. Once the mod has its own procedure data this may no longer be supported.

## NRST

The nearest airports, with distance, bearing and longest runway; "H" marks a heliport. Click one to select it, or
double-click to go direct to it.

- **DTO**: direct to the selected airport.
- **INFO**: its details.
- **+FPL**: adds it to the end of the plan.
- **HELI**: shows heliports too.

## DTO

Direct-to: the active target's bearing, distance and estimated time of arrival (ETA). To go direct somewhere else,
type an airport's ident, ICAO or IATA code in the box and press Enter (or **ENTER**).

- **HDG**: sets the heading bug to the bearing, for flying it with HDG instead of NAV.
- **INFO**: the target's details.
- **CLEAR**: ends the direct-to.

A direct-to makes a new leg from where you are now. To somewhere that isn't in the plan, it takes over from the plan
(FPL shows "DTO … active (off the plan)"); pick a leg with **ACT LEG** on FPL to go back to the plan. A direct-to
never changes the autopilot's mode: the autopilot follows it only in NAV.

## INFO

One airport in full: its codes, place, elevation and position, its bearing and distance from you, its runways
(size, surface, lit or not), and its radio frequencies: weather broadcasts first (ATIS, AWOS, ASOS), then clearance,
ground, tower, the common traffic frequency and departure / approach, then the rest. The frequencies come from
OurAirports and aren't complete for every airport. It shows the direct-to target, or the airport selected on NRST.

- **DTO**: direct to this airport.
- **NRST**: back to the nearest list.
- Click a frequency to put it in the radio's standby (see RADIO).

## RADIO

Your COM radio. You listen and talk on the **ACTIVE** frequency. You set the next one in **STANDBY**, then press **⇄** to
swap the two.

- **Set standby**: scroll over it (left of the point: whole MHz, right of it: 25 kHz steps), type it and press **SET**, or
  click a frequency on an airport's INFO page.
- **Hearing**: the station you're receiving on the active frequency. Try an airport's ATIS: a spoken weather report. You
  have to be close and high enough, as with a real radio.
- **Volume**: **−** and **+**, or scroll over it. The game's master volume and its Intercom slider count too.
- **Squelch**: **AUTO** keeps the static quiet. **OPEN** lets it through, with signals too weak for AUTO.
- **Talking**: whether others can hear you. Join a Flight server first (SYS, NETWORK), set a key for "Push to talk (COM)"
  in Options > Controls, and hold it while you speak. Others hear you if they're tuned to your frequency and in range.

## UTIL

Timers. They count game time, so they stop while the game is paused.

- **Generic timer**: a stopwatch counting up, or down from a set time (switch with **UP / DOWN**; set the time by
  scrolling over its hours, minutes or seconds while it's stopped). **START / STOP** and **RESET**.
- **Flight timer**: time airborne. Starts at lift-off. **RST FLT** sets it back to zero.
- **Departure time**: the clock at lift-off. **RST DEP** takes the time again.

## SYS

Four views, picked with the first four softkeys:

- **SETUP**: your settings, kept across restarts. Click a row (or scroll) to pick one, then click its value or use
  **◀ ▶** to change it. **DEFAULT** puts it back. Changed values show in cyan. Covers the theme, the time format (UTC, local 24 h or 12 h), game or real-time clock, and the data bar's four fields.
  - The **radar altimeter** section is also here: **ZERO RA** and **CLEAR** (see [Planes](planes.md#the-radar-altimeter)).
  - Moving the instruments and the game's UI layouts aren't here: they're in BeamNG.Flight's settings, from the plane
    icon (see [Getting started](getting-started.md#the-settings-and-ui-layouts)).
- **NETWORK**: fly with others. Type your name and a Flight server's address (from whoever runs it), then press **JOIN**.
  The line beside the buttons says whether you're connected, or what's wrong. **LEAVE** disconnects. It needs the
  BeamNG.Flight companion; what is sent is in [Data and network](data.md#flying-with-others).
- **STATUS**: the versions of the game, BeamNG.Earth and this mod. Useful in a bug report.
- **DEBUG**: switches for testing that real units don't have.

## HELP

This guide, inside the unit. It opens on a **quick reference**: the default keys, a line per page and per autopilot
mode, and first-time setup. The button with three bars at the top left opens the chapters, and under the one you're
reading its sections; click one to go there. **‹** and **›** step through the chapters. Links to other parts of the
guide jump there; links to websites show their address when you hover over them (the game only opens BeamNG's own
websites). When the MFD is wide enough, the menu sits beside the text and stays open until you close it with the same
button. The scroll wheel scrolls the text. HELP remembers where you were when you switch pages.
