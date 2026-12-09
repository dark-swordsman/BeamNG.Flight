# Milestone 3: airports

OurAirports' airports and runways in the game; the nearest airports; direct-to with bearing, distance and ETA;
airport lights in the world. Issues #13 (data), #14 (nearest and direct-to), #15 / #58-#60 (airport lights).

Status: data approach agreed with dark (2026-12-04): keep heliports, data generated and gitignored.

## Getting the data in (#13)

What we found:

- OurAirports (public domain) has `airports.csv` (86k rows, 12.8 MB) and `runways.csv` (50k rows, 4.1 MB).
  BeamNG.Earth's launcher downloads both into its cache, outside the game's file system.
- Game Lua can't reach that cache: GE `io.open` goes through the game's virtual file system (an absolute path
  outside it is "No such file or directory"), `os.getenv` gives nothing (docs/QUIRKS.md).
- BeamNG.Earth's API has no airports. Its `places` (Overture POIs) might name an airport but has no runways, and only
  answers for map cells its app has around the player.
- Without closed airports and balloon ports: 72,680 airports (23,321 of them heliports) and 44,718 open runways. Only
  17,542 runways have both ends' coordinates; the rest have ident, length, width and surface only.
- A compact tab-separated file of all of that is 6.7 MB (2.6 MB zipped). GE Lua reads it in 7 ms; parsing every line
  into a table per airport took 400 ms in one go: a visible hitch.

Proposal:

- **A build tool, `tools/build_airports.py`**, downloads the two CSVs from OurAirports (or reads a folder given with
  `--from`, e.g. BeamNG.Earth's cache) and writes one compact file into the mod:
  `lua/ge/extensions/beamngFlight/data/airports.tsv`. Kept: ident, type, name, lat / lon, elevation (ft MSL), IATA
  code; runways: idents, length, width, surface, both ends' lat / lon / elevation / true heading / displaced
  threshold. Dropped: closed airports, balloon ports, closed runways. Heliports stay (dark: keep everything, filter in
  the UI); so do seaplane bases (the CL-215). 72,681 airports, 44,718 runways, 8.9 MB.
- **Frequencies and navaids (#37, 2026-12-08, data format 2).** The tool also reads `airport-frequencies.csv` (each
  airport's type, frequency, description, under its runways) and `navaids.csv` (VOR, NDB, DME, TACAN and pairings:
  ident, type, name, position, elevation, frequency, DME channel and position, slaved and magnetic variation, usage,
  power, associated airport; their own lines after all the airports, for #20). Frequencies are integers in kHz, so
  they compare exactly; every positive one is kept, HF and military UHF too (a radio filters to its band). The
  loader reads frequencies into `airports.get(i).freqs` and skips record types it doesn't know, so new ones don't
  break it. The MFD's INFO page lists the frequencies. 29,685 frequencies, 11,008 navaids; 10.4 MB in all.
  BeamNG.Earth's cache has only the first two CSVs: with `--from`, the others are downloaded.
- **Not in git.** The file is generated (gitignored); `tools/release.sh` runs the tool so each release ships fresh
  data, and a dev runs it once after cloning. Committing it would add megabytes to the history at every refresh.
- **Loaded in the background.** `beamngFlight/airports.lua`, run by the core, parses the file a slice per frame (4 ms each,
  0.8 s in all) into flat arrays plus a 1° lat / lon grid for nearest-airport lookups and an ident
  index (ident, ICAO, IATA, GPS code). Status `loading` → `ok`, or `error` with the reason (file missing: "run
  tools/build_airports.py").
- Off BeamNG.Earth there's no lat / lon: the airport features report `inactive` ("no position: needs BeamNG.Earth").

Alternatives not taken: reading BeamNG.Earth's cache at runtime (impossible, see above, and its internals); Overture
places (no runways, patchy); downloading from the game (HTTPS from game Lua unchecked, #28; the data would still
need a build step); parsing in the UI (no Workers there, one thread with every app, and fetching a mod file is slow:
docs/QUIRKS.md); tiles loaded on demand (more files
and code for a load that fits in a second of background frames; revisit if memory or time says so).

## Nearest airports and direct-to (#14)

- An airports panel in the BeamNG.Flight app: the ~10 nearest airports (heliports hidden by default) (ident, name, distance, bearing, longest
  runway), refreshed about once a second, sent to the UI only when the list changes (docs/ARCHITECTURE.md). A search
  box takes an ident.
- Direct-to: pick one; the flight state gets `dtoBearing` (initial great-circle true course, deg), `dtoDist` (m),
  `dtoEta` (s, from ground speed), shown on the PFD. One button sets the heading bug to the bearing; following the
  great circle on its own is the NAV mode of milestone 4.

## Airport lights (#15, #58, #59, #60)

Agreed with dark 2026-12-06. Rules and numbers: `docs/references/airport-lighting.md` (FAA AIM 2-1, AC 150/5340-30J,
JO 7110.65 3-4). BeamNG.Earth draws the runways (surface, markings) but no lights; KBJC 30R's drawn threshold matched
OurAirports' runway end to ~3 m across, so lights are placed from our data. Ours for the foreseeable future (dark).

- **Drawing** (tested at KBJC / KDEN 2026-12-06, details and numbers in docs/QUIRKS.md; test tool
  `dev/beamng_flight_dev/.../beamngFlightDev/lighttest.lua`): each light a **halo billboard** (a `.dae` quad with a
  `BB::` node, so it faces the camera and stays round from any side; the game's corona texture, corona-style
  translucent `AddAlpha` material, double-sided). The halo's bright centre is the light: no separate core quad
  (dark). Steady lights as **Forest items** (100000 held ~60 fps; cheap to add), one small Forest per airport from a
  pool. **Directional** lights (threshold green out / red in, the yellow caution zone, red before a displaced
  threshold, later approach lights) as **TSStatics**, a set per side, only the side facing the camera shown (one dot
  product per set per frame): a Forest ignores `hidden` (tested), a TSStatic doesn't.
- **Size by distance** (dark: "an inverse log curve", tested): the halo `.dae` holds 13 sizes of its quad (1x to 64x,
  steps of 1.41, `tools/halo_dae.py`) and the engine picks one by the light's size on screen, no Lua: real size
  until the light is 12 px, then shrinking slowly (size ^ 0.25), never under 5 px.
- **Brightness by distance** (dark agreed: "the Allard fade"): each size has its own material, so its brightness is
  set for the distances it's drawn at: log(E / Et) relative to near, E from Allard's law with the light's intensity
  in candela, Et a night threshold of 2e-8 lux (calibrated with dark: the marine standard's 2e-7 cut runways off at
  ~7 km), the air's extinction from the visibility (`docs/references/airport-lighting.md` "How far lights are
  seen"). A step-1 edge light (15 cd) fades out at ~15 km (8 NM);
  brighter lights and higher steps carry further. Each light type is its intensity by step, its colour and its step
  rule; PAPI, approach lights and the beacon get theirs in #58-#60. Written at most once a second (the distances move
  with the field of view), only when a value changed.
- **Brightness between lights** (#58, dark agreed 2026-12-06): near brightness = the sun's base × (I / 15 cd)^0.5,
  Stevens' power law for a point source, so each type's candela sets how bright it looks with no hand tuning (a
  1,500 cd PAPI at night 10× a step-1 edge light); the Allard fade then runs against each light's own near value.
  The game's exposure only leaves a narrow range before a halo's centre clips (QUIRKS), so real ratios are squeezed
  by this rule.
- **PAPI** (#58, tested at KDEN 2026-12-06, night, dusk, day over snow): 4 boxes (2 on small runways) on the left,
  inboard 50 ft from the edge (30 ft for 2 boxes), 30 ft apart, at D = TCH × cot(lowest on-path aim) past the landing
  threshold (TCH 50 ft for 4 boxes: 1010 ft; 40 ft for 2: 833 ft; at most a third of the landing length), aims round
  3° per AC Tables 7-2 / 7-3. Each box one TSStatic with its own colour (`instanceColor`, QUIRKS), set each frame
  from the camera's angle above its beam plane: red to white through pink across the 3′ transition, dimmed by the
  isocandela figure (AC 150/5345-28H Figure 3-1) toward ±10° across / ±4° up or down, dark from behind. Always on:
  30,000 cd by day, 5 % at night, switched by the sun (night below +1°, day above +3°: the photocell); the eye's
  threshold follows the sun from our night value to the RVR formula's by day (~7 km). Deliberate differences: one
  night setting (real: 5 % or 20 % by the surroundings), no 45-75 s switching delay, no glide slope / TCH data per
  runway yet (#39). By day, over snow, added light tops out: readable to ~4 km; an opaque daytime dot is the fallback
  if grass shows the same (LATER).
- **Brightness by the sun** (tested at night, dusk, day): the game's auto exposure can't be read, so the base
  brightness follows the sun's elevation (`sunsky.elevation`): 0.16x at night (dark: 0.08x looked half as bright;
  green keeps its colour to ~0.16x), ~1x with
  the sun a few degrees up, 16x+ by day. Lights off = their materials dark (a Forest can't hide).
- **Steps** ([ATC] TBL 3-4-9 / 3-4-10, night): HIRL step 1 above 5 mi visibility, 2 at 3-5, 3 at 1-3, 4 below 1;
  MIRL 1 above 3 mi, 2 at 1-3, 3 below 1. Intensities ([RVR] Table 3-1): 15 / 120 / 500 / 2,500 / 10,000 cd, used for
  MIRL and the threshold / end lights too until their own figures are read (LATER).
- **Never delete in bulk:** deleting thousands of shape objects, or any Forest (even empty), crashed the game three
  times (crash-reports/). Remove items in batches (300 a frame) and keep Forests for reuse (BeamNG.Earth pools
  them). Positions via `beamngEarth_api.toGame` / `groundHeight`; after a rebase each light goes to the same real place
  (`fromOldFrame`): TSStatics moved, Forest items made again in a fresh pool Forest (items can't be moved; adding is
  cheap) and the old one emptied in batches. Built in `lua/ge/extensions/beamngFlight/lights.lua`.
- **Adding a light type** (for #59, #60; what #58 settled, so less testing is needed):
  - Its intensity in candela per step / mode from the equipment spec; the brightness rule does the rest (no hand
    tuning). Calibrated in game with dark: night base 0.16 for 15 cd; a 1,500 cd PAPI (10×) reads right at night;
    the sun table's day end (4 at +15° sun) makes a 30,000 cd PAPI readable to ~4 km over snow, ~6 km over grass.
  - Colour per object (a light that changes colour or brightness on its own: PAPI, flashers): one TSStatic with
    `instanceColor` on an `instanceDiffuse` material, written only on a change, then `updateInstanceRenderData()`.
    Steady lights: Forest items; two-colour sets: TSStatics shown by side.
  - Its own shape and size curve when it must stand out far away (`tools/halo_dae.py --min-px N`, the same N in its
    Lua curve). 5 vs 8 px looks the same; 10 px is clearly larger; past ~12 px neighbours 9 m apart merge by 2-4 km.
  - A brightness floor out to the range the documents give (`papiFloor`), or the Allard fade blacks it out early by
    day. Range capped by the visibility.
  - Testing: the dev camera on its own geometry (`beamngFlightDev_remote.papi` as the model), the bar at screen
    centre; check night, dusk (sun ~+4°), just after sunset (~-1.5°), day over snow and over grass. Step the time of
    day, never jump it (QUIRKS). Shared materials: a test that sets them by hand dims every light; reload our code
    after. dark checks visuals in game; screenshots are for numbers (positions, pixel sizes) only.
- **What each runway end has:** rules, since OurAirports has only `lighted`, length, width and the airport's kind.
  Edge + threshold / end lights on lighted runways (HIRL on large airports' runways of 7000 ft or more, MIRL
  otherwise). Instrument runways (ours: medium and large airports' runways of 5000 ft or more): 4 threshold lights a
  side and the yellow caution zone; visual runways 3 a side, all white;
  PAPI on every lighted end (4 boxes at medium / large airports or >= 6000 ft, else 2). Approach lights (#59, dark
  agreed 2026-12-07): an ALSF-2 on both ends of large airports' runways of 7000 ft or more, a MALSR on both ends of
  other instrument runways, REIL on every other lighted end. Real US practice puts an ALSF-2 on CAT II / III ends and
  a MALSR on most other ILS ends, often on one end only, so this is wrong on about half the ends, but most ILS ends
  get what a pilot expects. The rules stay as the fallback where no data exists; real per-end data from FAA NASR
  later (#39).
- **Approach lights and REIL** (#59; layouts JO 6850.2C Figures 2-1 to 2-4 and 4-1, references "Approach light
  systems"): the ALSF-2's and MALSR's lights placed exactly as the figures give them, on the extended centre line
  from the landing threshold, each bar's ground height taken once on the centre line. They stand on their **light plane** (JO 6850.2C 201a, 202a; `lightPlane`): level at the threshold's elevation, raised by one segment of at most +2 % from 200 ft out where the ground would come through it, each light's beam centre 0.6 m above it; where the ground falls away they stand on taller masts (KDEN: up to 17 m). The threshold bar, the inner stations and REIL sit at runway level. That also keeps them clear of the far terrain the engine draws coarser than it is (QUIRKS), which hid them at 0.6-3 m above the ground; a lift growing with distance was tried and dropped (it made them sink as you approached; dark, 2026-12-07). Steady approach lights are
  TSStatics in a set on the threshold line, shown from the approach side only (they're aimed into the approach); the
  ALS's green threshold bar replaces the runway's own green threshold lights at that end (a displaced threshold keeps
  its wing bars and gets no ALS bar). The ALSF-2's lights that only its full mode shows (bars between the SSALR's,
  the 500 ft bar, side rows, the crossbar's and threshold bar's outer parts, the inner flashers) are hidden in SSALR
  mode. Each system has its own halo shapes and materials (`alsh*` ALSF-2, `alsm*` MALSR, `sfl`, `rail`, `reil`), so
  its brightness follows its own steps and on / off. Flashers are TSStatics shown and hidden each frame: a sequence
  fires farthest first, 1/60 s apart, each lit 1/30 s (a real flash is ~0.25 ms, under a frame; the FAA's exact
  timing spec not read), twice a second, in game time (paused, they stop); each end starts at its own time. REIL:
  both at once, twice a second (unidirectional units, 120 a minute). Flashers use the PAPI's 10 px size floor.
- **Approach light intensities** (references): ALSF-2 white 20,000 cd at step 5 (ICAO), red side rows 5,000, green
  threshold half the white (ours); MALSR white 10,000 cd at step 3 (ours: no figure read for its PAR-38 lamps), green
  half; flashers 20,000 cd effective at high (a maker's sheet); REIL 15,000 / 1,500 / 300 cd. Steps by JO 6850.2C
  Table 2-3. Not yet calibrated in game against the runway lights (night base 0.16 for 15 cd: an ALS at night step 1
  is 32 cd for the ALSF-2 but 400 cd for a MALSR, whose halos may clip white).
- **When on:** following JO 7110.65 3-4: runway lights and REIL from sunset to sunrise (the sun's elevation) and by
  day under 2 mi (3-4-10); approach lights at night and by day at 5 mi or less (3-4-5; the ceiling < 1000 ft half
  waits for cloud data from BeamNG.Earth, docs/earth-api-wishlist/cloud-base.md); sequenced flashers only under 3 mi
  (3-4-7); the ALSF-2 in full at 3/4 mi or less, in its SSALR mode otherwise (3-4-9); PAPI always; beacon at night.
  Steps by the visibility from TBL 3-4-1 / 3-4-5 / 3-4-7 / 3-4-8. Visibility from
  `beamngEarth_api.weather().visibilityM`; Mod Dev Tools can set a test visibility (`lights.setTestVisibility`).
  Deliberate differences for now: with no ATC there's no runway "in use", so every lighted runway is lit at night
  and in low visibility; no pilot requests (steps 4-5 at night, flashers in clear weather) until radios (#48).
  Realism grows with features (radios #48, ATIS #61).
- Only airports within ~40 km of the camera.

Issues: #15 runway edge and threshold / end lights (and the shared light layer), #58 PAPI, #59 approach lights /
REIL / sequenced flashers, #60 beacon. Then #61 ATIS as the first radio function (dark).
