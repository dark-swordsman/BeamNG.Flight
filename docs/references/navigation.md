# Navigation: references

Magnetic and true directions, for anything that speaks or shows a direction in compass terms (the ATIS's wind, #61;
later the HSI, headings and runways). Started 2026-12-09.

- **The US/UK World Magnetic Model for 2025-2030 (WMM2025)**, NOAA NCEI and the British Geological Survey for the
  NGA / UK Defence Geographic Centre, released December 2024; public domain.
  <https://www.ncei.noaa.gov/products/world-magnetic-model> (coefficients: "WMM2025COF.zip", with `WMM.COF` and
  `WMM2025_TestValues.txt`; technical report: <https://www.ncei.noaa.gov/products/world-magnetic-model/technical-report>)
  - The coefficient file (degree and order 12, g / h in nT and their yearly change, epoch 2025.0): copied into
    `lua/ge/extensions/beamngFlight/magvar.lua`.
  - The method (geodetic to geocentric latitude on WGS84, Schmidt semi-normalised associated Legendre functions,
    the field's north / east / down parts, rotated back to geodetic; declination = atan2(east, north)): the
    technical report's equations. Checked against all 100 rows of the test values file: declination within 0.005°.
  - Valid 2025.0-2030.0; the next model (WMM2030) is due at the end of 2029.
- Magnetic bearing = true bearing - declination (declination east positive): the usual convention ("east is least,
  west is best"), FAA Pilot's Handbook of Aeronautical Knowledge (FAA-H-8083-25C), chapter 16 "Navigation",
  "Variation" (section to check).

## Flight plan files (#101)

- **Little Navmap user manual, "Files", section "Little Navmap Flight Plan File Format"** (LNMPLN), release "latest"
  as read 2026-12-10, <https://www.littlenavmap.org/manuals/littlenavmap/release/latest/en/FILES.html#flight-plan-file-format>,
  and its XML schema, <https://www.littlenavmap.org/schema/lnmpln.xsd>. Primary (the program's author).
  - Root `LittleNavmap` > `Flightplan`: `Header` (`CruisingAlt` / `CruisingAltF`, feet), `Procedures` (`SID`, `STAR`,
    `Approach`, by name only: "procedure waypoints are never included"), `Alternates`, `Waypoints` > `Waypoint`
    (`Ident`, `Name`, `Type` = AIRPORT / VOR / NDB / WAYPOINT / USER / UNKNOWN, `Pos` with `Lat`, `Lon` in signed
    decimal degrees and `Alt` in feet). "Order of elements does not matter." Read by
    `lua/ge/extensions/beamngFlight/planfiles.lua`.
  - `Pos Alt` is the airport's elevation on airports and the planned altitude on other waypoints (the manual's
    example: 30000 on en-route fixes under a 30000 ft cruise).
- **Little Navmap user manual, "Menus", 9.1.5 "Save Flight Plan" and 9.1.6 "Save Flight Plan as LNMPLN"**,
  <https://www.littlenavmap.org/manuals/littlenavmap/release/latest/en/MENUS.html>: how a player saves the file;
  the Multiexport tip (an export path for the native format) used in the player guide; and that Little Navmap keeps
  unsaved changes in a temporary file, `little_navmap.lnmpln` in its settings folder ("Files" manual page), the
  likely way into a live plan later.
- **Little Navmap user manual, "Flight Plan Formats"**, 45.4 and 45.5.42 "GPX",
  <https://www.littlenavmap.org/manuals/littlenavmap/release/latest/en/FLIGHTPLANFMT.html>: "Procedure waypoints
  are excluded from most file formats by default, except for GPX"; GPX holds "a simple waypoint list of the flight
  plan". A real export (Little Navmap 3.2.4 beta, 2026-12-10) has the route as `<rte>` / `<rtept lat lon>` with
  `<ele>` in metres, `<name>` the ident and `<desc>` the type (Airport, Intersection, VOR, User for runway and
  intercept points), the cruise altitude in the route's `<desc>` ("... at 32500 ft, IFR").
