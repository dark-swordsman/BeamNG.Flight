# Airport lighting: references

How real airports light their runways, approaches and themselves, for the runway lights, approach aids and beacon
(#15 and the issues split from it). US (FAA) standards; ICAO's are close but not identical. Checked 2026-12-06.

## Quick reference

| Light | Colour | Where | Spacing / count | Source |
|---|---|---|---|---|
| Runway edge | white; yellow toward landing over last 2000 ft or half (instrument runways) | 2-10 ft outside the edge | ≤ 200 ft (61 m) | [AC] 2.3.1 |
| Threshold / end | green outward, red toward the runway | 2-10 ft before the threshold | 3 per side (visual), 4 (instrument), 10 ft apart | [AC] 2.3.2 |
| Centre line (some precision rwys) | white; red/white last 3000 ft; red last 1000 ft | on the centre line | 50 ft | [AIM] 2-1-5 |
| Touchdown zone (some precision rwys) | white bars | 100 ft to 3000 ft past threshold | two rows | [AIM] 2-1-5 |
| PAPI 4-box | per unit: white above aim, red below; aims +30' +10' −10' −30' round 3° | left side, inboard unit 50 ft from edge | units 20-30 ft apart; ~900-1000 ft past threshold | [AC] 7.4.4, 7.5.4 |
| PAPI 2-box | aims +15' / −15' | as above (30 ft from edge on small GA) | 2 units | [AC] Table 7-3 |
| REIL | white flashes, synchronised | 40 ft outside each edge, at the threshold line | 2 | [AC] 7.4.2 |
| MALSF | white bars, green threshold bar; 3 outer flashers | 200-1400 ft out on the extended centre line | 7 bars × 5 lights; extra bars at 1000 ft | [AC] 7.4.1 |
| ODALS | white strobes in sequence | 300-1500 ft out, plus a REIL pair | 5 + 2 | [AC] 7.4.3 |
| Beacon | white / green alternating (land) | on the airport | 24-30 flashes / min | [AIM] 2-1-9 |
| Taxiway | edge blue, centre line green | | | [AIM] 2-1-10 |

On the PAPI: 2 white + 2 red = on the path, more white = high, more red = low.

## Documents

**[AIM]** FAA, *Aeronautical Information Manual*, chapter 2 "Aeronautical Lighting and Other Airport Visual Aids",
section 1 "Airport Lighting Aids", paragraphs 2-1-1 to 2-1-10. Primary, for pilots: what the lights look like and
mean. https://www.faa.gov/air_traffic/publications/atpubs/aim_html/chap2_section_1.html

**[AC]** FAA, Advisory Circular AC 150/5340-30J, *Design and Installation Details for Airport Visual Aids*,
2018-02-12. Primary, for airport designers: where the lights go, how many, which colour in which direction.
https://www.faa.gov/documentLibrary/media/Advisory_Circular/150-5340-30J.pdf

Not read yet: FAA JO 6850.2 *Visual Guidance Lighting Systems* (the FAA-owned approach light systems: ALSF-2, MALSR,
SSALR layouts in full); AC 150/5345-12 (beacons); FAA NASR data (each US runway end's real approach lights, glide
slope indicator and REIL: a data source, not a standard; see #39).

## What we took

**Runway edge lights** ([AIM] 2-1-4; [AC] 2.2-2.3.1)
- Three kinds by brightness: LIRL (low, visual runways at small airports), MIRL (medium, visual or non-precision
  instrument runways), HIRL (high, precision instrument runways). [AC] 2.2.
- White, except on instrument runways: the last 2000 ft or half the runway, whichever is less, is yellow toward the
  landing direction (a caution zone for the rollout), white the other way. [AIM] 2-1-4; [AC] 2.3.1.1.2.
- In two lines parallel to the centre line, 2-10 ft outside the runway edge (10 ft where jets use it), symmetric so
  that opposite lights are square across; at most 200 ft (61 m) apart along the runway, counted from the
  threshold lights. [AC] 2.3.1.2.1.

**Threshold and runway end lights** ([AIM] 2-1-4; [AC] 2.3.2)
- One fixture, two colours: green outward (the threshold, to a landing aircraft), red toward the runway (its end, to
  a departing one). [AC] 2.3.2.1.1.
- A line square to the runway, 2-10 ft before the threshold, in two groups either side of the centre line; the
  outermost light of each group in line with the edge lights, the others on 10 ft centres inward. Three lights per
  group on visual runways (LIRL / MIRL), four on instrument runways (MIRL / HIRL). [AC] 2.3.2.2.1.
- Displaced threshold: the threshold lights stand outboard (innermost in line with the edge lights, then 10 ft
  apart outward); the edge lights before it show red toward the approach. [AC] 2.3.2.1.2, 2.3.2.2.2.

**In-runway lights** ([AIM] 2-1-5): on some precision runways only.
- Centre line lights every 50 ft: white, then alternating red / white over the last 3000 ft, all red over the last
  1000 ft.
- Touchdown zone lights: two rows of white transverse bars either side of the centre line, from 100 ft past the
  threshold to 3000 ft or the runway's midpoint, whichever is less.

**PAPI** (precision approach path indicator) ([AIM] 2-1-2; [AC] 7.4.4, 7.5.4)
- A row of 4 light units (L-880), or 2 (L-881) on smaller runways without electronic guidance, normally on the left
  of the runway, square to it. Each unit shows white above its aiming angle and red below. [AC] 7.4.4, 7.3.6.4.5.
- Aiming, 4 units, from the one nearest the runway: 30' above the glide path, 10' above, 10' below, 30' below (so on
  the path: 2 white, 2 red; high: more white; low: more red). 2 units: 15' above, 15' below. [AC] Table 7-2, 7-3.
- Glide path 3° standard (up to 4° on non-jet runways for obstacles). [AC] 7.5.4.3.4.
- Placement: the inboard unit 50 ft (15 m) from the runway edge (30 ft on small GA runways), units 20-30 ft apart.
  [AC] 7.5.4.7. Distance from the threshold: D = TCH × cot(lowest on-path signal), e.g. TCH 45 ft at 2°50' gives
  ~909 ft. [AC] 7.5.4.3.1-6. Threshold crossing height by aircraft group: GA 40 ft, B737 class 45 ft, B757 class 50
  ft, widebodies 75 ft. [AC] Table 7-1. On an ILS runway the PAPI's path matches the glide slope's. [AC] 7.5.4.2.
- Visible about 5 miles by day, up to 20 at night; guidance within ±10° of the centre line to 3.4 NM. [AIM] 2-1-2.
- VASI (older, 2 or 3 bars of red / white units) and other glide slope indicators exist; PAPI is the current one.

**Approach light systems** ([AIM] 2-1-1; [AC] 7.4.1, 7.4.3)
- From the threshold out into the approach: 2400-3000 ft for precision runways, 1400-1500 ft for non-precision.
  Sequenced flashers look like a ball of light running toward the runway twice a second. [AIM] 2-1-1.
- MALSF: a green threshold bar, then 7 white centre-line bars of 5 lights from ~200 ft to ~1400 ft out, two extra
  5-light bars either side of the bar at 1000 ft, flashers on the 3 outermost bars. [AC] 7.4.1. (MALSR, the common
  one at ILS runways, adds runway alignment indicator flashers further out: JO 6850.2, not read yet.)
- ODALS: 5 strobes on the extended centre line from 300 ft out, 300 ft apart, plus a REIL pair, flashing in
  sequence. [AC] 7.4.3.

**REIL** (runway end identifier lights) ([AIM] 2-1-3; [AC] 7.4.2)
- Two synchronised flashing white lights either side of the threshold, ideally 40 ft out from the runway edge in
  line with the threshold lights. Not on the same end as a MALSF. [AC] 7.4.2, 7.3.4.

**Airport beacon** ([AIM] 2-1-9)
- 24-30 flashes a minute (airports). White and green: lighted land airport; white and yellow: water airport;
  military: white-white (two quick white flashes) between greens. Most effective 1-10° above the horizon.
- Operated from dusk to dawn (photocell or timer); by day it may mean the weather is below VFR minimums.

**Taxiway lights** ([AIM] 2-1-10): edge lights blue, centre line lights green. (BeamNG.Earth draws no taxiways yet.)

**Control** ([AIM] 2-1-7, 2-1-8): the tower sets the lights; at untowered airports the pilot keys the microphone 7 /
5 / 3 times in 5 seconds for high / medium / low, on for 15 minutes. Needs radios (#48); until then our lights are
on from dusk to dawn.
