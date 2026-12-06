# Clock, timers and the MFD data bar: references

What real units do with the system time, the timers and the MFD's top data bar, for #33. Checked 2026-12-06.

## Documents

**[NXI-PG]** Garmin, *G1000 NXi Pilot's Guide for the Cessna Nav III*, 190-02177-00 Rev. A. Primary, one maker's
integrated flight deck. Read through a flight school's copy:
https://www.dbq.edu/media/Academics/VPAcademicAffairs/AcademicDepartments/Aviation/Forms/G1000-NXi-Pilot's-Guide-Sections-1---5.pdf

**[NAV3-CRG]** Garmin, *G1000 Cockpit Reference Guide for the Cessna Nav III*, 190-00384-13 Rev. B, "Generic Timer"
(Flight Instruments, p. 1-2). Primary. https://static.garmin.com/pumac/190-00384-13_0B_Web.pdf

## What we took

- **Data bar** [NXI-PG] section 5 "Navigation Status Box and Data Bar", p. 120-121: the MFD's top bar has four data
  fields, each one item from a list (BRG, DEST, DIS, DTG, DTK, END, ESA, ETA, ETE, FLT, FOB, FOD, GS, MSA, TAS, TKE,
  TRK, VSR, XTK), picked on the system setup page; defaults GS, DTK, TRK, ETE. Ours: the same defaults, picked on SYS
  SETUP (`DATA_FIELDS` in `ui/modules/apps/BeamNGFlight/shared/common.js`). Not yet: fuel (END, FOB, FOD), safe
  altitudes (ESA, MSA), VSR. Difference: our data bar is a row under the page tabs, with the clock at its right end.
- **System time** [NXI-PG] section 1, "System Time", p. 32-33: the time format (local 12 h, local 24 h, UTC) is a
  system setup choice. Ours: SYS SETUP "Time format", the same three. Our own addition: game time (the sim's clock,
  default) or real time (tagged IRL), and a STOP tag while the game's clock stands still (dark, 2026-12-04).
- **Generic timer** [NXI-PG] section 1, "Utility Page", p. 37-38; [NAV3-CRG] p. 1-2: counts up, or down from a set
  HH:MM:SS; a countdown that reaches zero carries on counting up; reset before zero goes back to the set time, reset
  counting up goes to zero. On the PFD's timer window (TMR/REF softkey) and the MFD's utility page, the same timer.
  Ours: on the MFD's UTIL page only (the PFD readout is for later). Difference: RESET always stops, and a countdown
  that has passed zero resets to its set time, not zero (else only switching modes gets the countdown back); RESET
  again clears the set time to 0 (where real units clear the field). The set
  time's hours, minutes and seconds are each set with the wheel over them (as the guide's HH:MM:SS fields).
- **Flight timer and departure time** [NXI-PG] p. 38-39: the flight timer counts from power-up or from lift-off (a
  choice), and resets to zero; the departure time is recorded at power-up or lift-off and can be reset to now. Ours:
  from lift-off only (power-up has no clear meaning in the game yet), counting time airborne; "reset departure"
  takes now when airborne, else waits for the next lift-off. Departure time and ETA are always game time, also when
  the clock shows real time (ETE is counted in game seconds). Lift-off and landing from the radar altitude and ground
  speed (`lua/ge/extensions/beamngFlight/clock.lua`), as the guide doesn't say how the unit decides it.
