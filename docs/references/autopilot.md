# Autopilot: references

What real autopilots do, from their documentation, for the autopilot modes (docs/feature-specs/autopilot.md,
#40, #42). Checked 2026-12-06.

## Documents

**[FAA-AAH]** FAA, *Advanced Avionics Handbook*, FAA-H-8083-6 (2009), chapter 4 "Automated Flight Control".
Primary, generic (no one maker).
https://www.faa.gov/regulations_policies/handbooks_manuals/aviation/advanced_avionics_handbook (chapter 4 also at
https://www.faasafety.gov/files/events/SO/SO15/2025/SO15138466/FAA-H-8083-6-Chapter4__AutomatedFlightControl.pdf)

**[G1000-PG]** Garmin, *G1000 Pilot's Guide for the Cessna Citation Mustang*, 190-00494-04 Rev. A, section 7
"Automatic Flight Control System" (GFC 700). Primary, one maker's GA autopilot (no autothrottle). Part of it online at
https://www.skyservices-flightacademy.com/wp-content/uploads/2018/08/g_1000_pilot_guide_part_3.pdf (pages 413-435).

**[DA40-AFMS]** Garmin, *FAA Approved Airplane Flight Manual Supplement, GFC 700 AFCS in a Diamond DA40 / DA40F*.
Primary, procedures and limits for the same autopilot.
https://static.garmincdn.com/pumac/G1000:DiamondDA40_40FLegacySysSWVersions_AirplaneFlightManualSupplement_GFC700AFCSDA40_DA40F_.pdf

**[G1000-PG-YD]** The same guide as [G1000-PG], section 7.5 "Autopilot and yaw damper operation", pp. 439-441 (PDF
pp. 53-55 of the part linked above): what the yaw damper senses (yaw rate and roll attitude for Dutch roll, lateral
acceleration for turn coordination) and how the AP, YD and disconnect switches engage and disengage it.

**[AIRLINER-FLCH]** Airliner flight level change with autothrottle (Boeing 757/767/777 FCOM wording, quoted).
Secondary: we have no FCOM itself, only quotes on
https://wiki.flightgear.org/757/767_Autopilot_and_autothrottle and
https://www.pprune.org/tech-log/661135-777-thr-mode-logic-2.html. Find a primary source before relying on details.

**[AC-25.1329]** FAA Advisory Circular AC 25.1329-1C, *Approval of Flight Guidance Systems* (2014), chapter 3
section 29 "Autothrust Engagement, Disengagement, and Indications" and section 30 "Override". Primary; transport
category aircraft (airliners), the generic rules autopilots and auto-throttles are certified against.
https://www.faa.gov/documentLibrary/media/Advisory_Circular/AC_25_1329-1C.pdf

**[FAA-ADM]** M. Peters, M. A. Konyak, *The Engineering Analysis and Design of the Aircraft Dynamics Model for the
FAA Target Generation Facility*, 99162-01, FAA William J. Hughes Technical Center (October 2012), sections 7.2-7.3
"The Heading Capture Algorithm", pp. 150-152. Primary (an FAA simulation model of airliner-class flight, not one
unit's manual). https://www.faa.gov/sites/faa.gov/files/about/office_org/headquarters_offices/ang/AircraftDynamicsModel.pdf

**[NASA-TN-1970]** W. P. Gilbert, *Analytical Study of Effects of Autopilot Operation on Motions of a Subsonic
Jet-Transport Airplane in Severe Turbulence*, NASA TN D-5818 (1970), NTRS 19700018068. Primary; the PDF from NTRS's
download link has a text layer (the citation page's viewer may not). Read 2026-12-10: p. 7 and figure 3, the
autopilot's channels on a swept-wing jet transport. Roll: bank angle, roll rate and heading error, the heading-error
gain "increased with indicated airspeed". Yaw: a yaw damper on yaw rate alone, its gain decreasing with indicated
airspeed, through a band-pass filter of 0.6-2.5 rad/s (for #4). Pitch: attitude error, and pitch rate with a gain
decreasing with airspeed. https://ntrs.nasa.gov/api/citations/19700018068/downloads/19700018068.pdf

**[FAA-AFH]** FAA, *Airplane Flying Handbook*, FAA-H-8083-3C (2021), whole book; chapter 13 "Transition to
Complex Airplanes", "Yaw Damper", p. 13-8. Primary, generic. Kept whole for local searching.
https://www.faa.gov/sites/faa.gov/files/regulations_policies/handbooks_manuals/aviation/airplane_handbook/00_afh_full.pdf

**[NASA-TMX-1971]** S. Osder, F. Neuman, J. Foster (Sperry Flight Systems and NASA Ames), *Digital Autopilots: Design
Considerations and Simulator Evaluations*, NASA TM X-62,094 (October 1971), NTRS 19720004293. Primary; a jet
transport's digital autopilot, the yaw / turn coordination channel in section "Yaw Stabilization and Turn
Coordination" (PDF pp. 44-48, figures 3-1 and 3-2). Page numbers here are the PDF's, not the printed ones.
https://ntrs.nasa.gov/api/citations/19720004293/downloads/19720004293.pdf

**[NASA-CR-2208]** F. O. Smetana et al. (North Carolina State University), *A Design Study for a Simple-to-Fly,
Constant Attitude Light Aircraft*, NASA CR-2208 (March 1973), NTRS 19730009310. Primary; a light (propeller) aircraft's
turn coordinator on sideslip and bank, "Turn Coordinator—Inner Loop" (PDF p. 87 on, figures 22-29).
https://ntrs.nasa.gov/api/citations/19730009310/downloads/19730009310.pdf

**[AIRBUS-RUDDER]** Airbus, "Use of Rudder", *Safety First* (April 2025). Primary, one maker's current airliners (the
maker's own safety magazine, not a manual). https://safetyfirst.airbus.com/use-of-rudder/

**[A300-NTSB]** Airbus A300-600 documents in the NTSB public docket of the American Airlines 587 accident (2001),
DCA02MA001, https://data.ntsb.gov/Docket/?NTSBNumber=DCA02MA001. Primary: Airbus's own manual pages and system
presentations, entered as evidence. The accident came from large alternating rudder inputs by the crew, not from
the yaw damper; these pages describe the aircraft as designed (an early-1980s design, pre-accident). Downloads only
with the docket page as referrer (a plain link answers an empty file). The ones we use:
- Exhibit 9-B, *A300-600 Yaw Damper System Overview* (Airbus presentation, December 2001), p. 2: the yaw damper
  computer's block diagram.
- Exhibit 9-C, *A300-600 Yaw Autopilot System Overview* (Airbus presentation, May 2002), p. 4: the autopilot's yaw
  inner loop.
- Operations 2, attachment R, *Excerpts from the A300-600 FCOM Volume 1*, PDF p. 12 "Yaw damper" (a scan; our text
  copy is OCR).
- Operations 2, attachment N, *FCOM Bulletin 15/1, Use of Rudder on Transport Category Airplanes* (written after the
  accident), pp. 2-4.

## What we took

Mode display
- Armed modes white, active (engaged) green. [FAA-AAH] p. 4-10; [G1000-PG] p. 415.
- Armed mode shown beside the active one; on capture it moves to the active field and flashes for 10 s.
  [G1000-PG] p. 415, p. 434 ("to the left of the active lateral mode").
- Mode keys are press on, press off: pressing the key of the active mode returns that axis to its default (ROL /
  PIT). [G1000-PG] p. 415.

Altitude
- ALT holds the current altitude, rounded to 10 ft, independent of the selected altitude (preselect).
  [G1000-PG] p. 417.
- Turning the preselect while in ALT changes the preselect only, not the held altitude. [G1000-PG] p. 417.
- ALTS (selected altitude capture) arms automatically in PIT, VS, FLC (and GA, VNAV). Nearing the preselect it
  becomes active (green ALTS, white ALT armed); at 50 ft it becomes ALT holding the preselect. [G1000-PG] p. 416-417.
  The documents don't say how "nearing" is computed.
- Changing the preselect while ALTS is active: reverts to PIT with ALTS armed for the new value. It's the use of
  the knob that does it (every click). [G1000-PG] p. 416. Whether a capture can happen on a value the knob only
  passes through isn't documented.
- The altitude knob sets the preselect in 100 ft clicks (10 ft only under approach conditions). [G1000-PG] p. 408.
  Hence our panel's wheel and step button: 100 / 1000 ft.
- Generic: VS with altitude hold armed; at the selected altitude it changes from armed to engaged. [FAA-AAH]
  p. 4-8.
- VS takes the current vertical speed, rounded to 100 fpm, as its reference. [G1000-PG] p. 418.
- Set the preselect before VS or FLC, or the autopilot may capture the current altitude right away.
  [DA40-AFMS] section on VS and FLC procedures; [G1000-PG] p. 419.

Flight level change
- FLC holds an airspeed reference, set to the current airspeed when pressed, while climbing or descending to the
  preselect. [G1000-PG] p. 419.
- Without an autothrottle the pilot sets the power; FLC holds level flight until the power or the speed reference
  allows climbing or descending toward the preselect; it never climbs or descends away from it. [G1000-PG] p. 419;
  [DA40-AFMS] FLC procedure; generic power management: [FAA-AAH] p. 4-11.
- With an autothrottle (airliners): the speed is the selected speed (MCP speed window), not resynced on pressing;
  thrust to the climb limit going up, toward idle going down (then HOLD, levers
  free); at the selected altitude pitch goes to ALT and the autothrottle back to SPD. [AIRLINER-FLCH], secondary.

Navigation
- NAV pressed with the course deviation more than one dot: armed; less than one dot: captures at once.
  [G1000-PG] p. 434. How an armed NAV decides to capture isn't documented.
- Generic: intercept with the heading bug, arm NAV; on reaching the course the heading mode disengages and NAV goes
  from armed to engaged. [FAA-AAH] p. 4-11 to 4-12.

Auto-throttle (SPD, #46)
- A separate function from the autopilot: its own engage controls, and its own quick disconnect on the thrust
  levers (the autopilot's is on the control wheel). [AC-25.1329] section 29.a-b, p. 19-21. So disconnecting the
  autopilot leaves it running, and it can run with the autopilot off.
- Disconnecting it gives a caution: after an automatic disconnect it stays until the crew cancels it; after a
  manual one, for some minimum period (or until cancelled). The engaged annunciation goes away. [AC-25.1329] 29.b(1),
  p. 20.
- The disconnect must be smooth, without a thrust jump. [AC-25.1329] 29.b(3), p. 20.
- The pilot moving the thrust levers: it may stay engaged, or disconnect if that's unlikely to happen by accident
  and is alerted. [AC-25.1329] 30.c(3), p. 22.

Heading capture (HDG, NAV's intercept; #128)
- Bank in proportion to the heading error, limited; no integral term needed (heading is the integral of the bank).
  Beyond about 15 deg of error a constant bank (nominally 30 deg) toward the heading. [FAA-ADM] 7.2-7.3, pp. 150-152.
- The gain scheduled with airspeed, k_psi proportional to V / g, "which accounts for variations in airspeed": the
  roll-out then takes the same time at any speed. [FAA-ADM] eq. 7.65, p. 152; [NASA-TN-1970] (gain rising with IAS).
- Ours: tan(bank) = TAS x (error / tau) / g, limited to the profile's bank limit (the same law, with the nonlinear
  form so large errors saturate at the limit: the constant-bank turn). tau per profile (`hdgTau`, default 6 s).
  LATER: airliners' bank limit in AUTO varies with true airspeed (secondary: crew study cards), not modelled.

Yaw damper and turn coordination (#4; read 2026-12-10, not built yet)
- A yaw damper is a rudder servo driven by yaw rate (a rate gyro) or sideways acceleration (an accelerometer); it
  steadies yaw in turbulence and, on swept-wing jets, damps Dutch roll. Off for takeoff and landing; most can be
  engaged without the autopilot. [FAA-AFH] p. 13-8.
- Plain yaw rate to rudder fights every steady turn: in a level coordinated turn the steady yaw rate is
  g/V sin(bank) cos(bank), so the rudder would hold a deflection that pushes the plane out of the turn. The standard
  fix is a washout (a high-pass filter) on the yaw rate. A fast washout lets less sideslip build up on entering and
  leaving a turn but gives less Dutch roll damping. [NASA-TMX-1971] PDF p. 47, eq. 3-2 to 3-7, fig. 3-2.
  [NASA-TN-1970]'s band-pass filter (0.6-2.5 rad/s) is the same idea.
- A washed-out yaw damper doesn't remove a steady slip. Turn coordination needs another signal: sideways acceleration
  fed back to the rudder ("to help minimize sideslip, both in turns or in response to gust disturbances"), or a
  computed sideslip-rate damper from yaw rate, sideways acceleration, bank and the aileron command. [NASA-TMX-1971]
  PDF pp. 44, 47.
- On a light aircraft: sideslip and bank fed back (no yaw rate, no washout), the sideslip loop coordinating turns and
  damping Dutch roll. [NASA-CR-2208] PDF p. 87.
- Today's airliners: yaw damping and turn coordination are automatic in normal flight; the flight control computers
  add them to the rudder, and pilots use the rudder in flight only for an engine failure (until trimmed) and
  crosswind landings. [AIRBUS-RUDDER].
- An airliner's yaw damper computer: turn coordination + yaw damping + engine failure compensation summed into one
  rudder command, scaled by a gain of 10 up to 165 kt CAS and 10 x (165 / CAS)^2 above (4.4 at 250 kt), then rate
  limited to +/-39 deg/s, into a servo that moves the rudder without moving the pedals. [A300-NTSB] exhibit 9-B p. 2;
  FCOM vol. 1 p. 12 (no pedal feedback).
- Its functions: Dutch roll damping, always; turn coordination when the pilot flies with enough wheel deflection, but
  not with the autopilot engaged in command, flaps at 40 deg or a stall warning; yaw compensation for an engine
  failure with the autopilot in takeoff or go-around mode. Two systems, one active and one standby. [A300-NTSB] FCOM
  vol. 1 p. 12.
- With the autopilot engaged its own yaw channel works the rudder from the bank error and roll rate, switched in
  only with slats out (approach, land, go-around), its gains 0.3 in cruise to about 2.5-3.5 for land / go-around.
  [A300-NTSB] exhibit 9-C p. 4.
- Pilots: the rudder isn't used for Dutch roll, even with both yaw dampers lost (yaw damper and the plane's own
  damping are enough); turn coordination by rudder only when both yaw dampers are lost. [A300-NTSB] FCOM bulletin
  15/1 pp. 2-3.
- Engaging (a light jet's autopilot): the AP key engages the autopilot and the yaw damper; the YD key the yaw damper
  alone; AP pressed again disengages the autopilot only; the YD key or the disconnect switch disengage both, with
  'AP' / 'YD' flashing amber for 5 s. Control wheel steering doesn't affect the yaw damper, and some automatic
  autopilot disconnects leave it on. [G1000-PG-YD] pp. 440-441.
- Ours (#4): YD engages and disengages as above; the law is yaw rate through a 2 s washout plus sideslip, scaled by
  (yawRefIas / IAS)^2 above yawRefIas (the A300's schedule), per plane in its profile. Differences: we use the
  measured sideslip, not lateral acceleration, for coordination (the probe has it directly); no roll-attitude term;
  no automatic disconnect on stall warning (we have no stall warning yet).
