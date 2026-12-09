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
