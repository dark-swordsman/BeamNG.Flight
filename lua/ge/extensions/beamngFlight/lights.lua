-- Airport lights (#15): runway edge and threshold / end lights at the lighted airports near the camera, drawn in the
-- 3D world. The shared light layer PAPI, approach lights and the beacon will use (#58-#60). Spec:
-- docs/feature-specs/airports.md "Airport lights"; rules and numbers: docs/references/airport-lighting.md (FAA AC
-- 150/5340-30J for where lights go, JO 7110.65 3-4 for when they're on and how bright, FAA-E-2772B for intensities).
--
-- What a pilot sees, and how it's made:
-- - Each light is a halo: a camera-facing quad with the game's corona texture (art/shapes/beamng_flight/halo_*.dae,
--   made by tools/halo_dae.py). The shape holds 13 sizes of the quad and the engine picks one by the light's size on
--   screen: real size near, then shrinking slowly with distance and never under a few pixels, so a runway still reads
--   as lines from far away. No Lua runs for that.
-- - Brightness: each of those sizes has its own material, set at most once a second (only when a value changed), as
--   base x (I / 15 cd) ^ 0.5 x fade (lightBrightness): the base from the sun's elevation (night 0.16, rising toward
--   day; runway lights are on from sunset to sunrise, JO 7110.65 3-4-10), the light's intensity I in candela compared
--   by Stevens' power law (a 1,500 cd PAPI looks 10x a 15 cd edge light), and the fade from Allard's law: log(E / Et)
--   against the light's own near value, E = I e^(-3 d / visibility) / d^2, Et the eye's threshold. So lights fade
--   out where a real one could no longer be seen (~15 km for a step-1 edge light on a clear night) and carry further
--   in steps 2-5. The game's exposure leaves only a narrow range before a halo's centre clips to white, which is why
--   real ratios are squeezed by a rule rather than shown as they are.
-- - Steady lights (the white edge lights) are items in a small Forest per airport: cheap by the thousand. Lights that
--   show a different colour each way (threshold green outward / red inward, the yellow caution zone toward a landing
--   aircraft, red edge lights before a displaced threshold) are TSStatics in sets: per set, the side facing the camera
--   is shown and the other hidden, from one dot product a frame (a Forest can't hide single items, or itself).
-- - Nothing is ever deleted (deleting Forests or many objects crashed the game three times, docs/QUIRKS.md): Forest
--   items are removed a batch a frame and the empty Forest goes back to a pool; TSStatics are hidden and reused.
--   Reloading our code adopts what the last load left (by name) and clears it the same way.
-- - The work that isn't needed every frame runs as jobs of the frame scheduler (scheduler.lua, #111), in the shared
--   budget: each airport's build ('lights build': plan its lights, wait for their ground heights, make the objects a
--   few at a time, each light already showing its right side), emptying old Forests ('lights removals') and the
--   brightness pass's material writes ('lights brightness'). Every frame, in M.update: which side of each set the
--   camera is on, the PAPI's colours, the flashers.
-- - A rebase (BeamNG.Earth moving the world's origin) moves the TSStatics and remakes the Forest items in a fresh
--   Forest from the pool (items can't be moved; adding is ~5 us each), the old one emptied in batches.
--
-- PAPI (precision approach path indicator, #58; AC 150/5340-30J 7.5.4, AC 150/5345-28H): a row of 4 boxes (2 on small
-- runways) on the left of each lighted runway end, about 1000 ft (2-box ~830 ft) past the threshold. Each box shows
-- white when the camera is above its aiming angle and red below; the aims are spread round a 3 deg glide path
-- (4 boxes: +30', +10', -10', -30', the one nearest the runway highest), so on the path a pilot sees 2 white + 2 red,
-- more white when high, more red when low. Each box is one TSStatic whose own colour (instanceColor, docs/QUIRKS.md)
-- is set every frame from the camera's angle: red blending through pink to white across a 3' band (the unit's
-- transition), dimmed toward the beam's edges as in the spec's isocandela figure (white 30,000 cd in the centre to
-- 5,000 at +-10 deg across / +-4 deg up or down, red half) and dark from behind. Always on, day and night (JO
-- 7110.65 3-4-3): full intensity by day, 5 % at night, switched by the sun like the real unit's photocell.
--
-- Approach lights and REIL (#59; FAA JO 6850.2C chapters 2 and 4 for the layouts, JO 7110.65 3-4 for when they're on
-- and at which step, AC 150/5345-51B for the flashers). Each lighted runway end gets one, by rule until real per-end
-- data comes (#39): an ALSF-2 on large airports' runways of 7000 ft or more, a MALSR on other instrument runways (ours:
-- medium / large airports, 5000 ft or more), REIL (two flashing lights either side of the threshold) elsewhere.
-- - ALSF-2 (the high intensity system for low-visibility landings): white 5-light bars every 100 ft from 100 to 2400 ft
--   out on the extended centre line, a 100 ft wide crossbar at 1000 ft, a short crossbar at 500 ft, red side rows over
--   the inner 900 ft (in line with the touchdown zone lights), a green threshold bar 45 ft past each runway edge, and
--   15 sequenced flashers from 1000 ft out. Towers run it in full only at 3/4 mile visibility or less (JO 7110.65
--   3-4-9); otherwise in its SSALR mode, a subset much like a MALSR (bars every 200 ft to 1400 ft, 5 flashers beyond).
-- - MALSR (the common one at instrument runways): a green threshold row, 5-light bars every 200 ft to 1400 ft, a
--   crossbar at 1000 ft, and 5 sequenced flashers (the RAIL, runway alignment indicator lights) from 1600 to 2400 ft.
-- - Sequenced flashers fire one after another toward the runway, twice a second: a ball of light running at the
--   threshold. A real flash lasts a fraction of a millisecond; ours stays lit SFL.holdS so a game frame shows it.
-- - Steady approach lights are aimed into the approach, so they show only on the approach side of the threshold (a set,
--   like the threshold lights). On: at night, and by day at 5 miles visibility or less (3-4-5; the ceiling rule waits
--   for cloud data). Flashers only under 3 miles (3-4-7). REIL with the runway lights (3-4-2). Brightness steps by the
--   visibility from 3-4-5 / 3-4-7 / 3-4-1, intensities by step from JO 6850.2C Table 2-3.

local M = {}

local FT = 0.3048
local MI = 1609.344

-- preferences and tuning, in one place (docs/SETTINGS.md)
local CFG = {
  radiusM = 40000,        -- airports with lights within this of the camera (spec)
  dropM = 44000,          -- and dropped beyond this (hysteresis)
  refreshS = 5,           -- how often the set of airports is checked
  materialsS = 1,         -- how often brightness is worked out again (dark: 1 s)
  halo = 1.6,             -- the halo's size near (m): the shape's scale
  lift = 0.6,             -- the halo's centre above the ground (m)
  groundPerS = 150,       -- new ground heights asked a second (x 4 lattice corners; BeamNG.Earth's cap ~2000 for all)
  nightBase = 0.16,       -- brightness at night (green kept its colour up to ~0.16, QUIRKS; dark: 0.08 half as bright)
}

-- the sun's elevation (deg) -> base brightness; runway lights on below SUN_ON (sunset)
local SUN_ON = 0
local SUN_HYST = 0.3
-- For a 15 cd light (a step-1 edge light); brighter ones scale up from it (lightBrightness). By day only the PAPI is
-- on: 4 at +15 deg (2026-12-06, KDEN over snow: 1 showed the PAPI at 1 km but not 4 km; 4x more did, 16x little
-- better, as added light over a white ground tops out). LATER: check -2 / 0 deg in game.
local SUN_BRIGHT = { { -90, CFG.nightBase }, { -6, CFG.nightBase }, { -3, 0.3 }, { 0, 0.6 }, { 5, 2 }, { 15, 4 } }

-- light colours (the corona material's tint; a warm white came out nearly neutral, so it's warmer than looks right)
local COLOURS = { white = { 1, 0.8, 0.5 }, yellow = { 1, 0.65, 0.05 }, green = { 0, 1, 0.25 }, red = { 1, 0.03, 0 },
  xenon = { 0.75, 0.85, 1 } }   -- the flashers: "bluish-white" (JO 6850.2C 200b), unfiltered xenon 4000-8000 K
-- the size curves (below): the runway lights' never shrink under 5 px, the PAPI's and the flashers' under 10 px
local CURVE = { near = 12, exp = 0.25, min = 5, step = math.sqrt(2), levels = 13 }
local BRIGHT_CURVE = { near = 12, exp = 0.25, min = 10, step = math.sqrt(2), levels = 13 }
-- Each halo shape (art/shapes/beamng_flight/halo_<kind>.dae) and its materials bnfLight_<kind>_L<level>: a kind is one
-- brightness (one intensity rule and on / off), so the approach systems have their own. alsh: the ALSF-2 (high
-- intensity), alsm: the MALSR's steady lights (medium); w / r / g: white, red, green. sfl: the ALSF-2's flashers,
-- rail: the MALSR's, reil: REIL. perObject: each object's own colour multiplies it (the PAPI).
local KINDS = {
  white = { rgb = COLOURS.white, curve = CURVE }, yellow = { rgb = COLOURS.yellow, curve = CURVE },
  green = { rgb = COLOURS.green, curve = CURVE }, red = { rgb = COLOURS.red, curve = CURVE },
  alshw = { rgb = COLOURS.white, curve = CURVE }, alshr = { rgb = COLOURS.red, curve = CURVE },
  alshg = { rgb = COLOURS.green, curve = CURVE },
  alsmw = { rgb = COLOURS.white, curve = CURVE }, alsmg = { rgb = COLOURS.green, curve = CURVE },
  sfl = { rgb = COLOURS.xenon, curve = BRIGHT_CURVE }, rail = { rgb = COLOURS.xenon, curve = BRIGHT_CURVE },
  reil = { rgb = COLOURS.xenon, curve = BRIGHT_CURVE },
  papi = { rgb = { 1, 1, 1 }, curve = BRIGHT_CURVE, perObject = true },
}

-- light intensity (cd) by step, HIRL edge lights (FAA-E-2772B Table 3-1). LATER: MIRL and threshold / end lights
-- have their own figures (AC 150/5345-46); until read, the same.
local STEP_CD = { 15, 120, 500, 2500, 10000 }
-- the runway lights' step by the visibility (miles), HIRL (JO 7110.65 TBL 3-4-8 / 3-4-9): at night, and by day when
-- they're on (under 2 miles, 3-4-10). LATER: MIRL's own (TBL 3-4-10) needs a material set per class.
local function runwayStep(visMi, night)
  if not night then return visMi < 1 and 5 or 4 end
  if visMi > 5 then return 1 elseif visMi >= 3 then return 2 elseif visMi >= 1 then return 3 end
  return 4
end

-- Approach lights (references: airport-lighting.md "Approach light systems"). Intensities at the top step: ALSF-2
-- steady white 20,000 cd (ICAO Annex 14 Figure A2-1's minimum average; the FAA's own figure not read), its red side
-- rows 5,000 (Figure A2-2) and green threshold half the white (ours); the MALSR's PAR-38 spot lamps 10,000 cd (ours: an
-- order of magnitude for a 150 W spot lamp; LATER: FAA-E-2968); flashers 20,000 cd effective (the top of the 8,000-
-- 20,000 a maker's MALSR sheet gives for FAA-E-2325); REIL 15,000 / 1,500 / 300 (AC 150/5345-51B Table 1, style E).
-- Relative intensity by step, top step first reversed: JO 6850.2C Table 2-3.
local ALS = {
  highCd = 20000, mediumCd = 10000, sflCd = 20000,
  redRel = 0.25, greenRel = 0.5,
  high = { 0.0016, 0.008, 0.04, 0.2, 1 },        -- ALSF-2 steady, steps 1-5
  medium = { 0.04, 0.2, 1 },                     -- MALS steady, steps 1-3
  sflHigh = { 0.023, 0.2, 1 },                   -- ALSF-2 flashers: low / medium / high
  rail = { 0.023, 0.1, 1 },                      -- MALSR flashers (RAIL), steps 1-3
  reilCd = { 300, 1500, 15000 },                 -- REIL, steps 1-3
  onDayMi = 5,                                   -- on by day at this visibility or less (3-4-5)
  sflMi = 3,                                     -- flashers below this (3-4-7)
  fullMi = 0.75,                                 -- ALSF-2 in full at this or less, else SSALR (3-4-9)
  runwayDayMi = 2,                               -- runway lights (and REIL) by day below this (3-4-10)
  highFt = 7000,                                 -- ALSF-2 on large airports' runways this long (ours, as HIRL)
}
-- the ALSF-2's step (JO 7110.65 TBL 3-4-5): night 1 above 3 mi, 2 at 1-3, 3 below 1; by day 2 to 5 at 5 / 3 / 1 mi
local function alsHighStep(visMi, night)
  if night then
    if visMi > 3 then return 1 elseif visMi >= 1 then return 2 end
    return 3
  end
  if visMi < 1 then return 5 elseif visMi < 3 then return 4 elseif visMi < 5 then return 3 end
  return 2
end
-- three-step systems: MALS, RAIL, REIL (TBL 3-4-7, 3-4-1): night 1 at 3 mi or more, 2 at 1-3, 3 below 1; by day 2 at
-- 2-5 mi, 3 below 2
local function threeStep(visMi, night)
  if night then
    if visMi >= 3 then return 1 elseif visMi >= 1 then return 2 end
    return 3
  end
  return visMi < 2 and 3 or 2
end
-- the ALSF-2's flashers follow its steady step (JO 6850.2C 210a): 4-5 high, 3 medium, 1-2 low
local function sflLevel(step) return step >= 4 and 3 or (step == 3 and 2 or 1) end

-- sequenced flashers and REIL in time (AC 150/5345-51B 3.4.2: REIL 120 a minute, both at once; JO 6850.2C: sequences
-- twice a second). stepS between one flasher and the next (ours: a maker's patent gives 16 or 33 ms); holdS how long a
-- flash stays lit (ours: a real one is ~0.25 ms, far under a game frame).
local SFL = { periodS = 0.5, stepS = 1 / 60, holdS = 1 / 30, reilPeriodS = 0.5 }

-- approach light layouts (JO 6850.2C Figures 2-1 to 2-4), feet: stations out from the threshold, offsets across from
-- the extended centre line
local ALSF2 = {
  barStations = { 100, 2400, 100 },             -- white centre line bars, first, last, step
  barLights = { -6.75, -3.375, 0, 3.375, 6.75 }, -- 5 lights, 40.5 in apart
  bar1000 = { 15, 50, 5 },                      -- the 1000 ft crossbar: 8 lights a side from 15 to 50 ft, 5 ft apart
  ssalr1000 = 35,                               -- in SSALR mode only out to 35 ft (a 70 ft crossbar, Figure 2-2)
  bar500 = { 13.9, 18.9, 23.9, 28.9 },          -- 4 a side, 5 ft apart, midway between the bar and the side rows
  sideRows = { 100, 900, 100 }, sideLights = { 36, 41, 46 },   -- red, in line with the TDZ bars (AC 3.3.2: 36 ft)
  thrOutFt = 45, thrStepFt = 5,                 -- green threshold bar: 5 ft apart, 45 ft past each edge
  sfl = { 1000, 2400, 100 },                    -- 15 flashers, one on each bar from 1000 ft
  ssalrMaxFt = 1400, ssalrStepFt = 200,         -- SSALR mode: steady bars every 200 ft to 1400 ft,
  railFrom = 1600,                              -- flashers every 200 ft from 1600 ft
}
local MALSR = {
  barStations = { 200, 1400, 200 }, barLights = { -5, -2.5, 0, 2.5, 5 },   -- 5 lights, ~2.5 ft apart
  bar1000 = { 23, 33, 2.5 },                    -- a 5-light bar each side, 66 ft wide in all
  rail = { 1600, 2400, 200 },                   -- 5 flashers
  thrStepFt = 10,                               -- green threshold: 10 ft apart, in line with the edge lights
}
local REIL_OUT_FT = 40                          -- from the runway edge, in line with the threshold lights (6850.2C 401)
-- the approach light plane (JO 6850.2C 200c, 201a, 202a): level at the threshold's elevation; raised by one sloping
-- segment of at most +2 % from 200 ft out where the ground would come through it
local PLANE = { flatFt = 200, maxUp = 0.02 }
-- lux: the eye's threshold for a point of light at night. Ours, calibrated: 2e-7 (marine lights' standard) cut a
-- step-1 runway off at ~7 km, short of what pilots see (dark, 2026-12-06); 2e-8 gives ~15 km (8 NM), between that
-- and the dark-adapted eye's limit for stars (~1e-8). References "How far lights are seen".
local ET = 2e-8
local D0 = 200            -- m: the distance brightness is relative to
-- how bright lights look against each other: Stevens' power law, brightness ~ intensity ^ 0.5 for a point source in
-- the dark (references "How far lights are seen"); relative to a 15 cd light. The game's exposure leaves only a narrow
-- range before a halo's centre clips to white (QUIRKS), so real ratios (15 cd to 30,000 cd) can't be shown as they
-- are: this squeezes them by a rule instead of by hand.
local REF_CD = 15
local GAIN_EXP = 0.5
local VIS_DEFAULT = 40000 -- m, when the weather gives none

-- placement (AC 150/5340-30J 2.3.1, 2.3.2)
local EDGE_MAX_M = 200 * FT     -- edge lights at most this far apart
local EDGE_OUT_M = 10 * FT      -- outside the runway edge (2-10 ft; 10 where jets use it)
local THR_BEFORE_M = 10 * FT    -- threshold / end lights before the threshold (2-10 ft)
local THR_STEP_M = 10 * FT      -- threshold lights 10 ft apart
local CAUTION_M = 2000 * FT     -- the yellow caution zone: the last 2000 ft or half the runway
local INSTRUMENT_FT = 5000      -- ours: medium / large airports' runways this long are instrument runways (spec)

-- PAPI (references: airport-lighting.md "PAPI")
local PAPI = {
  glideDeg = 3,                     -- the standard visual glide path (AC 7.5.4.3.4)
  aims4 = { 30, 10, -10, -30 },     -- arc minutes off the path, from the unit nearest the runway (AC Table 7-2)
  aims2 = { 15, -15 },              -- (AC Table 7-3)
  tch4Ft = 50, tch2Ft = 40,         -- threshold crossing height (AC Table 7-1; ours: groups 3 / 1), so D = TCH x
                                    -- cot(lowest on-path aim): 1010 ft (4-box, next to the 1000 ft aiming point), 833 ft
  inboard4Ft = 50, inboard2Ft = 30, -- the nearest unit from the runway edge (AC 7.5.4.7.1)
  spacingFt = 30,                   -- between units (20-30 ft, AC 7.5.4.7.2)
  fourBoxFt = 6000,                 -- 4 boxes at medium / large airports or on runways this long (spec)
  maxShare = 1 / 3,                 -- ours: at most this far down the landing length (short runways: near the threshold)
  bandMin = 3,                      -- the red / white transition, arc minutes (AC 150/5345-28H 3.2.1)
  dayCd = 30000,                    -- white, the beam's centre, day mode (AC 150/5345-28H Figure 3-1)
  night = 0.05,                     -- night mode: ~5 % or 20 % (3.3.8); ours one setting
  redRel = 0.5,                     -- red half the white (Figure 3-1)
  dayAboveDeg = 3, nightBelowDeg = 1, -- the photocell (50-60 / 25-35 fc) as the sun's elevation: ours, rough
  -- a brightness floor (dark, 2026-12-06): never fading under this share of its near brightness out to the range a
  -- real PAPI is seen at (AC 7.3.6.4.1: ~5 miles by day, up to 20 at night; never past the weather's visibility),
  -- then down to nothing over the last fadeShare of it. Like the halo's pixel floor: the Allard fade alone blacked it
  -- out from ~6 km by day.
  floor = 0.25, fadeShare = 0.2, rangeDayM = 5 * MI, rangeNightM = 20 * MI,
}
-- Figure 3-1's isocandela contours: half-width across (deg), half-height relative to the transition (deg), intensity
-- relative to the centre's. Shapes rounded as superellipses; past the last contour it fades out by FADE x its size.
local BEAM = { { 2, 2, 1 }, { 4, 2.5, 20 / 30 }, { 6, 3, 14 / 30 }, { 8, 3.5, 8 / 30 }, { 10, 4, 5 / 30 } }
local BEAM_FADE = 1.25
-- LATER: by day the halos add light to the scene, which tops out over a bright ground (snow: readable to ~4 km, red
-- weak). If grass shows the same, an opaque daytime dot for the PAPI (a second material, switched with the photocell).
-- LATER: night mode 20 % at airports in bright surroundings (AC 150/5345-28H 3.3.8) needs a second material set.
-- the eye's threshold (lux) by the sun's elevation: our night value, to the RVR formula's by day (FAA-E-2772B
-- 3.2.1.3.4, background 3000 cd/m^2: a 30,000 cd PAPI to ~7 km, AC 7.3.6.4.1 "about 5 miles by day")
local EYE_ET = { { -90, 2e-8 }, { -6, 2e-8 }, { 6, 3.4e-4 } }

-- the halos' size curves (CURVE, BRIGHT_CURVE above) must match the tools/halo_dae.py options each shape was made
-- with: the runway and steady approach lights' the tool's defaults (never under 5 px); the PAPI's and the flashers'
-- --min-px 10 (dark, 2026-12-06: easier to spot far out, as a bright light looks larger than a dim one).
local SHAPE_DIR = '/art/shapes/beamng_flight/'
local NAME = 'bnfLights'
local MAX_LIGHTS_PER_AIRPORT = 20000   -- (bounded: no airport has more)
local MAX_ADOPT = 4096
-- the scheduler's jobs (#111): how often each pauses, and their deadlines
local OBJ_YIELD = 64            -- object cost between pauses: a TSStatic counts 16 (~0.4 ms, measured), a Forest
                                --   item 1 (~5 us)
local STATIC_COST = 16
local LAYOUT_YIELD = 128        -- lights laid out between pauses (a big runway's ALSF-2: ~5 ms in one go)
local GROUND_YIELD = 512        -- lights looked at between pauses while getting ground heights
local REMOVE_YIELD = 100        -- Forest items removed between pauses (QUIRKS: removing in batches is safe)
local WRITE_YIELD = 4           -- material writes between pauses (~0.15 ms each: flush and reload)
local BUILD_DUE_MIN_S = 30      -- an airport's build is due when a plane at APPROACH_MPS would get there, at least
local APPROACH_MPS = 130        --   this late (~250 kt; the ground heights' rate sets the pace anyway, not the CPU)
local REMOVE_DUE_S = 10         -- old Forests emptied within this
local MAX_WAIT_FRAMES = 10000000   -- (bounded: a job gives up after waiting this many frames, ~2 days)

local log = function() end
local status = { state = 'inactive', reason = 'not started' }
local group = nil
local itemData = {}         -- colour -> TSForestItemData
local forestPool = {}       -- empty Forests to reuse
local forestN = 0
local staticPool = {}       -- colour -> hidden TSStatics to reuse
local removals = {}         -- { forest, items, i }: Forest items being removed (the 'lights removals' job)
local airports = {}         -- ident -> { ident, dist, lights, sets, forest, items, built, groundAsks }
local unlit = {}            -- ident -> true: no lighted runway with coordinates (skipped)
local refreshIn, materialsIn = 0, 0
local groundBudget = 0
local written = {}          -- material name -> the last brightness written
local night = false         -- the sun below the horizon (with hysteresis)
local lightsOn = false      -- the runway lights (and REIL)
local papiDay = false
local papiNow = nil         -- { I, Et, vis }: the PAPI's intensity and the eye's threshold now (updateMaterials)
local als = { on = false, sfl = false, full = false, gen = 0 }   -- approach lights now; gen counts mode changes
local visOverride = nil     -- m: a test visibility (dev tools), nil = the weather's
local flashT = 0            -- s of game time, for the flashers
local A = nil               -- beamngFlight/airports.lua
local scheduler = require('beamngFlight/scheduler')

local function setStatus(st, reason)
  if status.state == st and status.reason == reason then return end
  status = { state = st, reason = reason }
  log(st == 'error' and 'E' or 'I', 'lights: ' .. st .. (reason and (' (' .. reason .. ')') or ''))
end

local function earth()
  local api = rawget(_G, 'beamngEarth_api')
  if not (api and api.toGame and api.toGeo and api.groundHeight and api.has and api.has('frameChange')) then
    return nil
  end
  return api
end

-- ---- the halo's size curve and its brightness per size ----------------------------------------------------------

-- the width (px) tools/halo_dae.py aims a halo at, by its real width u (px)
local function aimPx(c, u)
  if u >= c.near then return u end
  return math.max(c.min, c.near * (u / c.near) ^ c.exp)
end

-- c.switchU[k]: the halo's on-screen width (px, at real size) below which level k + 1 is drawn
local function initCurve(c)
  c.switchU = {}
  for k = 0, c.levels - 2 do
    local lo, hi = 1e-6, 1e6
    for _ = 1, 200 do   -- (bisection, a fixed number of steps)
      local mid = math.sqrt(lo * hi)
      if c.step ^ (k + 0.5) * mid < aimPx(c, mid) then lo = mid else hi = mid end
    end
    c.switchU[k] = hi
  end
end

-- the distance (m) each size level of curve c is drawn at, for this field of view and screen height
local function levelDistances(c)
  local vm = GFXDevice and GFXDevice.getVideoMode and GFXDevice.getVideoMode()
  local fov = core_camera and core_camera.getFovRad and core_camera.getFovRad()
  local h = vm and tonumber(vm.height) or 1080
  fov = tonumber(fov) or math.rad(65)
  local f = h / 2 / math.tan(fov / 2)   -- (BeamNG's FOV is vertical) pixels per metre at 1 m
  local out = {}
  local sw = c.switchU
  for k = 0, c.levels - 1 do
    local u
    if k == 0 then u = CFG.halo * f / 100
    elseif k == c.levels - 1 then u = sw[k - 1] / 1.2   -- (just past where it starts: it runs on to infinity)
    else u = math.sqrt(sw[k - 1] * sw[k]) end
    out[k] = CFG.halo * f / u
  end
  return out
end

local function sunElevation()
  local sky = scenetree.findObject('sunsky')
  local e = sky and tonumber(sky.elevation)
  if e then return e end
  local env = rawget(_G, 'core_environment')
  local ls = env and env.getLightState and env.getLightState()
  if type(ls) == 'table' and ls.isNight ~= nil then return ls.isNight and -10 or 30 end
  return nil
end

-- a value by the sun's elevation from a table of { elevation, value } points, log-linear between them
local function bySun(tbl, e)
  if e <= tbl[1][1] then return tbl[1][2] end
  for i = 2, #tbl do
    local a, b = tbl[i - 1], tbl[i]
    if e <= b[1] then
      local t = (e - a[1]) / (b[1] - a[1])
      return math.exp(math.log(a[2]) + t * (math.log(b[2]) - math.log(a[2])))
    end
  end
  return tbl[#tbl][2]
end
local function sunBase(e) return bySun(SUN_BRIGHT, e) end

local function material(name, perObject)
  local m = scenetree.findObject(name)
  if not m then
    m = createObject('Material')
    m:setField('mapTo', 0, name)
    m.canSave = false
    -- the older material kind the game's own coronas use (client/core.lua Corona_Mat): unlit texture, added with
    -- its alpha as the falloff; double-sided, as a billboard can show the camera its back (QUIRKS)
    m:setField('diffuseMap', 0, '/core/art/special/corona.color.dds')
    m:setField('emissive', 0, '1')
    m:setField('translucent', 0, '1')
    m:setField('translucentBlendOp', 0, 'AddAlpha')
    m:setField('translucentZWrite', 0, '0')
    m:setField('castShadows', 0, '0')
    m:setField('doubleSided', 0, '1')
    -- the PAPI's: each object's instanceColor multiplies the colour (its own colour and brightness, QUIRKS)
    if perObject then m:setField('instanceDiffuse', 0, '1') end
    m:registerObject(name)
  end
  return m
end

local function setMaterial(name, c, b, perObject)
  local last = written[name]
  if last and math.abs(b - last) <= 0.02 * math.max(b, last) + 1e-6 then return false end
  local m = material(name, perObject)
  m:setField('diffuseColor', 0, string.format('%.5f %.5f %.5f 1', c[1] * b, c[2] * b, c[3] * b))
  m:flush()
  m:reload()
  written[name] = b
  return true
end

-- true when it wrote the material (it changed enough to)
local function setBrightness(kind, k, b)
  local K = KINDS[kind]
  return setMaterial('bnfLight_' .. kind .. '_L' .. k, K.rgb, b, K.perObject)
end

-- every light's brightness, by the sun, the visibility and the distance its size level is drawn at
-- a light's brightness near (its intensity I, cd, by the power law) times its fade with distance d (Allard: log(E / Et),
-- 1 at D0 and nearer, 0 where it could no longer be seen), the fade never under floor (default 0)
-- LATER: check the fade in real low visibility (BeamNG.Earth's fog, not the dev tools' test visibility, which leaves
-- the scene clear: #59, dark 2026-12-07: "looks good for now"). If lights carry too far or too short against the
-- game's own fog, tune here: the threshold Et (calibrated for clear nights, so generous in fog) or tie the extinction
-- to the fog the game draws rather than the weather's visibility.
local function lightBrightness(I, d, Et, vis, floor)
  local function E(x) return I * math.exp(-3 * x / vis) / (x * x) end
  local near = math.log10(E(D0) / Et)
  local fade = near > 0 and math.max(0, math.min(1, math.log10(math.max(E(d), 1e-30) / Et) / near)) or 0
  return (I / REF_CD) ^ GAIN_EXP * math.max(fade, floor or 0)
end

-- the PAPI's brightness floor at distance d (PAPI.floor): full out to the start of the last fadeShare of its range,
-- then down to 0 at the range's end
local function papiFloor(d, day, vis)
  local range = math.min(day and PAPI.rangeDayM or PAPI.rangeNightM, vis)
  local start = range * (1 - PAPI.fadeShare)
  if d <= start then return PAPI.floor end
  if d >= range then return 0 end
  return PAPI.floor * (range - d) / (range - start)
end

-- What's on and how bright, from the sun and the visibility (JO 7110.65 3-4): runway lights (and REIL) at night and
-- by day under 2 miles; approach lights at night and by day at 5 miles or less, their flashers under 3, the ALSF-2 in
-- full at 3/4 mile or less; each at its step for the visibility. The PAPI always.
local function updateMaterials(api)
  local e = sunElevation()
  if e then night = night and e < SUN_ON + SUN_HYST or e < SUN_ON - SUN_HYST end
  local w = api and api.weather and api.weather()
  local vis = visOverride or (w and tonumber(w.visibilityM)) or VIS_DEFAULT
  vis = math.max(50, vis)
  local visMi = vis / MI
  local known = e ~= nil   -- (no sun known: everything off but the PAPI's night mode)
  lightsOn = known and (night or visMi < ALS.runwayDayMi)
  local alsOn = known and (night or visMi <= ALS.onDayMi)
  local full = visMi <= ALS.fullMi
  if full ~= als.full then als.gen = als.gen + 1 end
  als.on, als.sfl, als.full = alsOn, alsOn and visMi < ALS.sflMi, full
  local base = known and sunBase(e) or 0
  local Et = night and ET or bySun(EYE_ET, e or -90)
  -- each kind's intensity (cd) now, 0 when off
  local hs, ms = alsHighStep(visMi, night), threeStep(visMi, night)
  local I = {
    white = lightsOn and STEP_CD[runwayStep(visMi, night)] or 0,
    alshw = alsOn and ALS.highCd * ALS.high[hs] or 0,
    alsmw = alsOn and ALS.mediumCd * ALS.medium[ms] or 0,
    sfl = alsOn and ALS.sflCd * ALS.sflHigh[sflLevel(hs)] or 0,
    rail = alsOn and ALS.sflCd * ALS.rail[ms] or 0,
    reil = lightsOn and ALS.reilCd[ms] or 0,
  }
  I.yellow, I.green, I.red = I.white, I.white, I.white
  I.alshr, I.alshg, I.alsmg = I.alshw * ALS.redRel, I.alshw * ALS.greenRel, I.alsmw * ALS.greenRel
  local dist = { [CURVE] = levelDistances(CURVE), [BRIGHT_CURVE] = levelDistances(BRIGHT_CURVE) }
  -- (the writes themselves as a job: each reloads a material, ~0.15 ms, and at dusk or after a load most of the ~180
  -- change at once: ~28 ms in one frame before #111)
  local writes = {}
  for kind, K in pairs(KINDS) do
    if not K.perObject then
      local d = dist[K.curve]
      for k = 0, K.curve.levels - 1 do
        writes[#writes + 1] = { kind, k, I[kind] > 0 and base * lightBrightness(I[kind], d[k], Et, vis) or 0 }
      end
    end
  end
  -- the PAPI: always on; day or night mode by the sun (the photocell; night mode when unknown, as when it fails)
  papiDay = e ~= nil and (papiDay and e > PAPI.nightBelowDeg or e > PAPI.dayAboveDeg)
  local pI = PAPI.dayCd * (papiDay and 1 or PAPI.night)
  local pEt = bySun(EYE_ET, e or -90)
  local pBase = sunBase(e or -90)
  local pDist = dist[BRIGHT_CURVE]
  for k = 0, BRIGHT_CURVE.levels - 1 do
    writes[#writes + 1] = { 'papi', k,
      pBase * lightBrightness(pI, pDist[k], pEt, vis, papiFloor(pDist[k], papiDay, vis)) }
  end
  papiNow = { I = pI, Et = pEt, vis = vis, day = papiDay }
  -- (a newer pass replaces one not done yet: its values are the current ones)
  scheduler.add({ id = 'lights:brightness', name = 'lights brightness', inS = CFG.materialsS, pace = true,
    co = function()
      local n = 0
      for i, w in ipairs(writes) do
        if setBrightness(w[1], w[2], w[3]) then
          n = n + 1
          if n % WRITE_YIELD == 0 then coroutine.yield(i / #writes) end
        end
      end
    end,
    onError = function(e) log('E', 'lights: brightness: ' .. tostring(e)) end })
end

-- ---- objects: pools, adopting what a last load left ---------------------------------------------------------------

local function ensureGroup()
  if group and scenetree.findObject(NAME) then return group end
  group = scenetree.findObject(NAME)
  if not group then
    group = createObject('SimGroup')
    group:registerObject(NAME)
    group.canSave = false
    scenetree.MissionGroup:addObject(group.obj or group)
  end
  return group
end

local function getItemData(colour)
  if itemData[colour] then return itemData[colour] end
  local name = 'bnfLight_item_' .. colour
  local d = scenetree.findObject(name)
  if not d then
    d = (worldEditorCppApi and worldEditorCppApi.createObject) and worldEditorCppApi.createObject('TSForestItemData')
      or createObject('TSForestItemData')
    d:setField('shapeFile', 0, SHAPE_DIR .. 'halo_' .. colour .. '.dae')
    d:setField('collidable', 0, '0')
    d:setField('windScale', 0, '0'); d:setField('branchAmp', 0, '0'); d:setField('detailAmp', 0, '0')
    d:registerObject(name)
    if Sim and Sim.getDataBlockSet then Sim.getDataBlockSet():addObject(d) end
  end
  itemData[colour] = d
  return d
end

local function takeForest()
  local f = table.remove(forestPool)
  if f then return f end
  forestN = forestN + 1
  local name = NAME .. '_forest_' .. forestN
  f = scenetree.findObject(name)   -- (a name left by an earlier load would be taken: skip on)
  for _ = 1, MAX_ADOPT do
    if not f then break end
    forestN = forestN + 1
    name = NAME .. '_forest_' .. forestN
    f = scenetree.findObject(name)
  end
  f = createObject('Forest')
  f:registerObject(name)
  ensureGroup():addObject(f.obj or f)
  return f
end

-- a Forest's items removed by a job of the scheduler, a batch at a time, then the Forest back to the pool (never
-- deleted: QUIRKS)
local startRemovals
local function releaseForest(f, items)
  if f then
    removals[#removals + 1] = { forest = f, items = items or {}, i = #(items or {}) }
    startRemovals()
  end
end

local function takeStatic(colour)
  local pool = staticPool[colour]
  local o = pool and table.remove(pool)
  if o then return o end
  o = createObject('TSStatic')
  o:setField('shapeName', 0, SHAPE_DIR .. 'halo_' .. colour .. '.dae')
  o:setField('collisionType', 0, 'None')
  o:setField('decalType', 0, 'None')
  o.canSave = false
  o:registerObject('')
  ensureGroup():addObject(o.obj)
  return o
end

local function releaseStatic(colour, o)
  o.hidden = true
  staticPool[colour] = staticPool[colour] or {}
  table.insert(staticPool[colour], o)
end

-- what the last load of this code left in the scene (it can't be deleted): TSStatics to the pools, Forests emptied
-- into the pool
local function adopt()
  local g = scenetree.findObject(NAME)
  if not g then return end
  group = g
  local n = math.min(MAX_ADOPT, g:getCount())
  local statics, forests = 0, 0
  for i = 0, n - 1 do
    local o = Sim.upcast(g:getObject(i))
    local cls = o and o:getClassName()
    if cls == 'TSStatic' then
      local colour = tostring(o:getField('shapeName', 0)):match('halo_(%w+)%.dae')
      if colour and KINDS[colour] then releaseStatic(colour, o); statics = statics + 1 end
    elseif cls == 'Forest' then
      local items = {}
      for _, it in pairs(o:getData():getItems() or {}) do items[#items + 1] = it end
      releaseForest(o, items)
      forests = forests + 1
      local num = tonumber(tostring(o:getName()):match('_forest_(%d+)$'))
      if num and num > forestN then forestN = num end
    end
  end
  if statics + forests > 0 then log('I', string.format('lights: adopted %d halos, %d Forests', statics, forests)) end
end

-- the job emptying the queued Forests, oldest first (one job for all of them; started again when more come)
function startRemovals()
  if scheduler.has('lights:removals') then return end
  scheduler.add({ id = 'lights:removals', name = 'lights removals', inS = REMOVE_DUE_S,
    co = function()
      for _ = 1, MAX_WAIT_FRAMES do   -- (bounded: each pass empties one Forest)
        local r = removals[1]
        if not r then return end
        local fd = r.forest:getData()
        for k = r.i, 1, -1 do
          fd:removeItem(r.items[k])
          r.items[k], r.i = nil, k - 1
          if k % REMOVE_YIELD == 0 then coroutine.yield() end
        end
        table.remove(removals, 1)
        forestPool[#forestPool + 1] = r.forest
      end
    end,
    onError = function(e) log('E', 'lights: removing Forest items: ' .. tostring(e)) end })
end

-- ---- layout: where an airport's lights go, by the FAA's rules -----------------------------------------------------

-- A runway end's approach lights or REIL (JO 6850.2C Figures 2-1, 2-3, 2-4, 4-1; the header above): lights added with
-- add(x, y, kind, set, 'out') (all aimed into the approach: shown from the approach side of the threshold), flasher
-- groups appended to flash, the end's lights as one system appended to systems (for its light plane). e: the end
-- (threshold tx, ty; outward ox, oy); half: half the runway's width (m); px, py: across. Each light's ground height
-- is taken on the centre line at its station (gx, gy): fewer ground asks, and a bar stays level.
-- LATER: more layouts as data needs them (#39): MALSF (3 flashers on the outer bars), ODALS, MALS, the 1400 ft
-- systems on non-precision runways, 3000 ft ones where the glide slope is under 2.75 deg (JO 6850.2C 15, 200). Each is
-- a table like ALSF2 / MALSR and a branch here.
-- LATER: sites that don't fit the plain layout: an approach system offset from the centre line or angled, one running
-- through a displaced threshold (semiflush lights on the pavement, 6850.2C 202a(4)), shortened systems where the
-- ground ends (a shore, a road). With real data these become per-end overrides rather than more rules.
local function approachLights(e, system, half, px, py, add, newSet, flash, systems)
  local set = newSet(e.tx, e.ty, e.ox, e.oy)
  local sys = { lights = {}, endId = e.ident, kind = system }
  local function put(stFt, offFt, kind, mode)
    local s, o = stFt * FT, offFt * FT
    local cx, cy = e.tx + e.ox * s, e.ty + e.oy * s
    local l = add(cx + px * o, cy + py * o, kind, set, 'out')
    if l then
      l.gx, l.gy, l.mode, l.st = cx, cy, mode, stFt
      sys.lights[#sys.lights + 1] = l
    end
    return l
  end
  local halfFt = half / FT
  local thrFt = -THR_BEFORE_M / FT                 -- (the threshold bar just outside the threshold: a negative station)
  -- (phase: each end's flashers start at their own time, as real systems aren't in step with each other)
  local group = { set = set, full = {}, ssalr = {}, offset = (#flash * 0.137) % SFL.periodS }
  if system == 'alsf2' then
    local A2 = ALSF2
    group.kind = 'sfl'
    for st = A2.barStations[1], A2.barStations[2], A2.barStations[3] do
      local ssalr = st <= A2.ssalrMaxFt and st % A2.ssalrStepFt == 0
      for _, off in ipairs(A2.barLights) do put(st, off, 'alshw', not ssalr and 'full' or nil) end
    end
    for _, sg in ipairs({ -1, 1 }) do
      for off = A2.bar1000[1], A2.bar1000[2] + 0.01, A2.bar1000[3] do
        put(1000, sg * off, 'alshw', off > A2.ssalr1000 + 0.01 and 'full' or nil)
      end
      for _, off in ipairs(A2.bar500) do put(500, sg * off, 'alshw', 'full') end
      for st = A2.sideRows[1], A2.sideRows[2], A2.sideRows[3] do
        for _, off in ipairs(A2.sideLights) do put(st, sg * off, 'alshr', 'full') end
      end
    end
    if e.disp == 0 then   -- (a displaced threshold keeps its own green wing bars)
      local w = halfFt + A2.thrOutFt
      local n = math.floor(2 * w / A2.thrStepFt + 0.5)
      for j = 0, n do
        local off = -w + j * 2 * w / n
        -- SSALR mode: only across the runway, out to the edge lights (Figure 2-2)
        put(thrFt, off, 'alshg', math.abs(off) > halfFt + EDGE_OUT_M / FT + 0.1 and 'full' or nil)
      end
    end
    for st = A2.sfl[2], A2.sfl[1], -A2.sfl[3] do   -- farthest first: the order they fire in
      local l = put(st, 0, 'sfl')
      if l then
        l.flash = true
        group.full[#group.full + 1] = l
        if st >= A2.railFrom and st % A2.ssalrStepFt == 0 then group.ssalr[#group.ssalr + 1] = l end
      end
    end
  elseif system == 'malsr' then
    local M2 = MALSR
    group.kind = 'rail'
    for st = M2.barStations[1], M2.barStations[2], M2.barStations[3] do
      for _, off in ipairs(M2.barLights) do put(st, off, 'alsmw') end
    end
    for _, sg in ipairs({ -1, 1 }) do
      for off = M2.bar1000[1], M2.bar1000[2] + 0.01, M2.bar1000[3] do put(1000, sg * off, 'alsmw') end
    end
    if e.disp == 0 then   -- a row 10 ft apart, its ends in line with the edge lights (18 lights on 150 ft)
      local w = halfFt + EDGE_OUT_M / FT
      local n = math.max(1, math.floor(2 * w / M2.thrStepFt + 0.5))
      for j = 0, n do put(thrFt, -w + j * 2 * w / n, 'alsmg') end
    end
    for st = M2.rail[2], M2.rail[1], -M2.rail[3] do
      local l = put(st, 0, 'rail')
      if l then l.flash = true; group.full[#group.full + 1] = l end
    end
    group.ssalr = group.full
  else
    -- REIL: two lights either side of the threshold, 40 ft out from the edge, in line with the threshold lights,
    -- flashing together (6850.2C 401; AC 150/5345-51B 3.4.2)
    group.kind, group.sync = 'reil', true
    for _, sg in ipairs({ -1, 1 }) do
      local l = put(thrFt, sg * (halfFt + REIL_OUT_FT), 'reil')
      if l then l.flash = true; group.full[#group.full + 1] = l end
    end
    group.ssalr = group.full
  end
  if #group.full > 0 then flash[#flash + 1] = group end
  if #sys.lights > 0 then systems[#systems + 1] = sys end
end

-- A system's light plane, once its ground heights (l.gz) are in: level at the threshold's elevation (the lowest
-- station: the threshold bar or REIL on the pavement) out to 200 ft, then one rising segment, as steep as the highest
-- ground past 200 ft needs, at most +2 % (JO 6850.2C 201a, 202a(1)-(3)); a light under ground even then stands on
-- the ground. Each light's beam centre CFG.lift above its plane, like the runway lights. Where the ground falls away
-- the plane stays level and the lights stand on taller masts (6850.2C 203: up to 40 ft and more on piers).
-- Deliberate differences: no lowered plane where the ground falls sharply (allowed at -1 % past 1500 ft, an economy
-- choice), no flashers below the plane (up to 4 ft, 202d(3)), and the slope runs from 200 ft to the end rather than
-- between chosen stations.
-- Far terrain: the engine draws it coarser than it is (TerrainBlock screenError 16 px: up to ~1.5 % of the distance
-- off), which hid lights standing 0.6-3 m above the ground beyond ~700 m (KDEN 16R, 2026-12-07). On the light plane
-- they showed at 16R and 17R from 1.2 km to 4 km with no lift (masts 3-17 m), so the lift with distance tried first
-- was dropped (dark: lights sinking as you approach looked odd). LATER: if an airport shows approach lights hidden by
-- far terrain, lift them only beyond a few km (out there nobody sees them move), or ask BeamNG.Earth for a lower
-- terrain screenError (4 px cost nothing measurable at KDEN, 2026-12-07, but GPU time can't be read).
-- LATER: piers over water: the plane stays level, but BeamNG.Earth's ground there may be the sea floor or the water;
-- check at an airport like KSFO 28L before trusting the masts' heights (and whether lights on piers need a structure).
-- LATER: the lowered plane (-1 % past 1500 ft for an ALSF-2, 202a(2)) where the ground drops sharply, if masts of
-- tens of metres show up somewhere they look wrong.
local function lightPlane(sys)
  local z0, s0 = nil, math.huge
  for _, l in ipairs(sys.lights) do
    if l.gz and l.st < s0 then s0, z0 = l.st, l.gz end
  end
  if not z0 then return end
  local g = 0
  for _, l in ipairs(sys.lights) do
    local run = (l.st - PLANE.flatFt) * FT
    if run > 0 and l.gz then g = math.max(g, (l.gz - z0) / run) end
  end
  g = math.min(g, PLANE.maxUp)
  local tallest = 0
  for _, l in ipairs(sys.lights) do
    local plane = z0 + g * math.max(0, (l.st - PLANE.flatFt) * FT)
    local zg = l.gz or z0
    l.z = math.max(plane, zg) + CFG.lift
    tallest = math.max(tallest, l.z - zg)
  end
  sys.slope, sys.tallest = g, tallest
end

-- An airport's lights in game coordinates (z later, from the ground): { lights = { x, y, colour, set, side }, sets =
-- { x, y, nx, ny }, flash = flasher groups }. A light with a set is a TSStatic shown when the camera is on its side of the set's line
-- ('out': where n points, 'in': the other side); one without is steady (a Forest item).
local function layout(apt, api, pause)
  local lights, sets, flash, systems = {}, {}, {}, {}
  local instrumentAirport = apt.kind == 'medium_airport' or apt.kind == 'large_airport'
  local function add(x, y, colour, set, side)
    if #lights >= MAX_LIGHTS_PER_AIRPORT then return nil end
    if pause and #lights % LAYOUT_YIELD == LAYOUT_YIELD - 1 then pause() end
    local l = { x = x, y = y, colour = colour, set = set, side = side }
    lights[#lights + 1] = l
    return l
  end
  local function newSet(x, y, nx, ny)
    sets[#sets + 1] = { x = x, y = y, nx = nx, ny = ny }
    return #sets
  end
  for _, r in ipairs(apt.runways or {}) do
    local e1, e2 = r.ends[1], r.ends[2]
    if r.lighted and e1.lat and e1.lon and e2.lat and e2.lon then
      local x1, y1 = api.toGame(e1.lat, e1.lon, 0)
      local x2, y2 = api.toGame(e2.lat, e2.lon, 0)
      if not (x1 and x2) then return nil end
      local dx, dy = x2 - x1, y2 - y1
      local len = math.sqrt(dx * dx + dy * dy)
      if len > 50 then
        local ux, uy = dx / len, dy / len           -- along, end 1 -> end 2
        local px, py = -uy, ux                      -- across
        local half = (r.widthFt or 75) * FT / 2
        local instrument = instrumentAirport and (r.lengthFt or len / FT) >= INSTRUMENT_FT
        local perSide = instrument and 4 or 3
        local caution = instrument and math.min(CAUTION_M, len / 2) or 0
        -- what each end gets ahead of it (rules until per-end data, #39: FAA NASR gives each US runway end's real
        -- approach system and REIL; replace this rule there, keep it as the fallback elsewhere)
        local system = (apt.kind == 'large_airport' and (r.lengthFt or len / FT) >= ALS.highFt) and 'alsf2'
          or (instrument and 'malsr' or 'reil')
        -- each end: its pavement end, outward direction, displaced threshold (m)
        local ends = {
          { x = x1, y = y1, ox = -ux, oy = -uy, disp = (e1.displacedFt or 0) * FT, ident = e1.ident },
          { x = x2, y = y2, ox = ux, oy = uy, disp = (e2.displacedFt or 0) * FT, ident = e2.ident },
        }
        for _, e in ipairs(ends) do
          if e.disp >= len / 2 then e.disp = 0 end   -- (bad data)
          e.tx, e.ty = e.x - e.ox * e.disp, e.y - e.oy * e.disp     -- the landing threshold
          if e.disp > 0 then
            -- displaced: green threshold lights outboard at the threshold (innermost in line with the edge lights,
            -- then 10 ft apart outward), seen from the approach; red end lights at the pavement end, seen from the
            -- runway (AC 2.3.2.1.2, 2.3.2.2.2)
            local sg = newSet(e.tx, e.ty, e.ox, e.oy)
            local bx, by = e.tx + e.ox * THR_BEFORE_M, e.ty + e.oy * THR_BEFORE_M
            for _, s in ipairs({ -1, 1 }) do
              for j = 0, perSide - 1 do
                local off = s * (half + EDGE_OUT_M + j * THR_STEP_M)
                add(bx + px * off, by + py * off, 'green', sg, 'out')
              end
            end
            local sr = newSet(e.x, e.y, e.ox, e.oy)
            local ex, ey = e.x + e.ox * THR_BEFORE_M, e.y + e.oy * THR_BEFORE_M
            for _, s in ipairs({ -1, 1 }) do
              for j = 0, perSide - 1 do
                local off = s * (half + EDGE_OUT_M - j * THR_STEP_M)
                add(ex + px * off, ey + py * off, 'red', sr, 'in')
              end
            end
            e.dispSet = sg
          else
            -- one fixture, two colours: green outward (to a landing aircraft), red inward (AC 2.3.2.1.1); where an
            -- approach light system has its own threshold bar, that is the green (JO 6850.2C 200)
            local st = newSet(e.x, e.y, e.ox, e.oy)
            local bx, by = e.x + e.ox * THR_BEFORE_M, e.y + e.oy * THR_BEFORE_M
            for _, s in ipairs({ -1, 1 }) do
              for j = 0, perSide - 1 do
                local off = s * (half + EDGE_OUT_M - j * THR_STEP_M)
                if system == 'reil' then add(bx + px * off, by + py * off, 'green', st, 'out') end
                add(bx + px * off, by + py * off, 'red', st, 'in')
              end
            end
          end
          if caution > 0 then   -- the zone's start, toward this end: yellow seen from behind it (a landing aircraft)
            e.cautionSet = newSet(e.x - e.ox * caution, e.y - e.oy * caution, e.ox, e.oy)
          end
          -- PAPI: on the left of a landing aircraft, a line of units square to the runway, D past the threshold
          -- (AC 7.4.4, 7.5.4); the beam plane at the centre line's height there (7.5.4.7.4)
          local four = instrumentAirport or (r.lengthFt or len / FT) >= PAPI.fourBoxFt
          local aims = four and PAPI.aims4 or PAPI.aims2
          local lowest = PAPI.glideDeg + aims[four and 3 or 2] / 60       -- the lowest on-path signal
          local d = (four and PAPI.tch4Ft or PAPI.tch2Ft) * FT / math.tan(math.rad(lowest))
          d = math.min(d, (len - e.disp) * PAPI.maxShare)
          local lx, ly = e.oy, -e.ox                                       -- left, flying inward (-ox, -oy)
          local cx, cy = e.tx - e.ox * d, e.ty - e.oy * d                  -- on the centre line, abeam the bar
          for j, aim in ipairs(aims) do
            local off = half + (four and PAPI.inboard4Ft or PAPI.inboard2Ft) * FT + (j - 1) * PAPI.spacingFt * FT
            local l = add(cx + lx * off, cy + ly * off, 'papi')
            if l then
              l.papi = { aim = PAPI.glideDeg + aim / 60, ax = e.ox, ay = e.oy, endId = e.ident }   -- beam: approach
              l.gx, l.gy = cx, cy
            end
          end
          approachLights(e, system, half, px, py, add, newSet, flash, systems)
        end
        -- edge lights: two lines along the pavement, evenly spaced, square across (AC 2.3.1.2.1)
        local n = math.max(1, math.ceil(len / EDGE_MAX_M))
        for k = 0, n do
          local s = len * k / n                            -- from end 1
          local ax, ay = x1 + ux * s, y1 + uy * s
          for _, side in ipairs({ -1, 1 }) do
            local x, y = ax + px * side * (half + EDGE_OUT_M), ay + py * side * (half + EDGE_OUT_M)
            local fromEnd = { s, len - s }                 -- to end 1, to end 2
            local done = false
            for i, e in ipairs(ends) do
              if not done and e.disp > 0 and fromEnd[i] < e.disp then
                -- before a displaced threshold: red toward the approach, white the other way (AC 2.3.1.1.3)
                add(x, y, 'red', e.dispSet, 'out'); add(x, y, 'white', e.dispSet, 'in')
                done = true
              end
            end
            for i, e in ipairs(ends) do
              if not done and e.cautionSet and fromEnd[i] <= caution then
                -- the caution zone: yellow toward an aircraft landing toward this end, white the other way
                add(x, y, 'yellow', e.cautionSet, 'in'); add(x, y, 'white', e.cautionSet, 'out')
                done = true
              end
            end
            if not done then add(x, y, 'white') end
          end
        end
      end
    end
    if pause then pause() end   -- (a job: a runway at a time)
  end
  return { lights = lights, sets = sets, flash = flash, systems = systems }
end

-- ---- airports: chosen, grounded, built, dropped ---------------------------------------------------------------

local function hasLights(apt)
  if apt.kind == 'heliport' or apt.kind == 'closed' then return false end
  for _, r in ipairs(apt.runways or {}) do
    if r.lighted and r.ends[1].lat and r.ends[2].lat then return true end
  end
  return false
end

local startBuild   -- (below: build needs dropAirport, refresh needs startBuild)
local function dropAirport(a)
  scheduler.cancel('lights:' .. a.ident)   -- (its build, if it wasn't done)
  for _, l in ipairs(a.lights or {}) do
    if l.obj then releaseStatic(l.colour, l.obj); l.obj = nil end
  end
  if a.forest then releaseForest(a.forest, a.items); a.forest, a.items = nil, nil end
  airports[a.ident] = nil
end

-- the airports within CFG.radiusM of the camera: new ones planned, far ones dropped
local function refresh(api)
  local cam = core_camera.getPosition()
  local lat, lon = api.toGeo(cam.x, cam.y, cam.z)
  if not lat then return end
  local found = A.within(lat, lon, CFG.dropM, function(i) return not unlit[A.ident(i)] end)
  local seen = {}
  for _, f in ipairs(found) do
    local id = A.ident(f.i)
    seen[id] = f.dist
    if not airports[id] and f.dist <= CFG.radiusM then
      local apt = A.get(f.i)
      if apt and hasLights(apt) then
        airports[id] = { ident = id, apt = apt, dist = f.dist }
        startBuild(airports[id])
      else
        unlit[id] = true
      end
    elseif airports[id] then
      airports[id].dist = f.dist
    end
  end
  for id, a in pairs(airports) do
    if not seen[id] then dropAirport(a) end
  end
end

-- the world ready for our objects: BeamNG.Earth's API, not rebasing, the airports and a level; nil otherwise
local function worldReady()
  local api = earth()
  if api and api.ready and api.ready() and not (api.rebasing and api.rebasing()) and A and A.ready()
    and scenetree.MissionGroup then
    return api
  end
end

-- inside a job: pause (the scheduler's yield), then wait (yield 'wait', a frame at a time) until the world is ready
-- again; returns BeamNG.Earth's API. A rebase while a build waits drops the airport and its job (M.rebased), so a
-- build never mixes coordinates from before and after one.
local function pauseJob(waitFirst, progress)
  coroutine.yield(waitFirst and 'wait' or progress)
  for _ = 1, MAX_WAIT_FRAMES do
    local api = worldReady()
    if api then return api end
    coroutine.yield('wait')
  end
  error('waited too long for BeamNG.Earth')
end

-- the side of set s the camera is on (true: outside, the approach side)
local function outsideOf(s, cam) return (cam.x - s.x) * s.nx + (cam.y - s.y) * s.ny > 0 end

-- whether a set's light is hidden: shown only to the side it faces, and an ALSF-2's 'full' lights only in full mode
local function setHidden(a, l)
  return ((l.side == 'out') ~= a.sets[l.set].outside) or (l.mode == 'full' and not als.full)
end

-- One airport's lights, built as a job of the frame scheduler: lay them out (a runway at a time), get their ground
-- heights (a few a second for everyone: BeamNG.Earth's lattice cap; the job waits between), then make the objects a
-- few at a time. Each set's light is made already showing or hidden for the camera's side, so nothing switches all at
-- once when the airport is done (~11 ms for a big one before #111).
local function build(a)
  local api = worldReady() or pauseJob(true)
  for _ = 1, MAX_WAIT_FRAMES do
    a.plan = layout(a.apt, api, function() api = pauseJob() end)
    if a.plan then break end
    api = pauseJob(true)                   -- (no game coordinates yet)
  end
  if not a.plan then error('no layout') end
  a.lights, a.sets, a.flash, a.systems = a.plan.lights, a.plan.sets, a.plan.flash, a.plan.systems
  a.ground = {}
  local waitSince = os.clock()
  if #a.lights == 0 then a.built = true; return end
  -- ground heights. Read once: an airport's heights and its approach lights' planes are worked out at build and never
  -- again (a rebase moves them exactly).
  -- LATER: right after the camera jumps somewhere, BeamNG.Earth can answer from coarse ground data (KDEN, 2026-12-07:
  -- 3.5 m off from a later build), and that stays until the airport is built again. If it shows, check the heights
  -- once more after its area has finished loading (api.ready() round the airport) and move the lights that changed.
  -- (lights sharing a ground point, gx / gy, ask once: a bar of approach lights, a PAPI)
  local slowLogged = false
  for _ = 1, MAX_WAIT_FRAMES do
    local missing = 0
    for i, l in ipairs(a.lights) do
      if i % GROUND_YIELD == 0 then api = pauseJob() end
      if not l.z then
        -- (the key made once: a big airport's pass runs every frame while it waits)
        if l.gx and not l.gkey then l.gkey = string.format('%.1f:%.1f', l.gx, l.gy) end
        local key = l.gkey
        if key and a.ground[key] then
          l.gz = a.ground[key]
          l.z = l.gz + CFG.lift
        elseif groundBudget >= 1 then
          groundBudget = groundBudget - 1
          local z = api.groundHeight(l.gx or l.x, l.gy or l.y)
          if z then
            l.gz, l.z = z, z + CFG.lift
            if key then a.ground[key] = z end
          else
            missing = missing + 1
          end
        else
          missing = missing + 1
        end
      end
    end
    if missing == 0 then break end
    if not slowLogged and os.clock() - waitSince > 60 then
      slowLogged = true
      log('W', string.format('lights: %s still waits for %d ground heights', a.ident, missing))
    end
    api = pauseJob(true)                   -- (more heights next frame: the budget refills in M.update)
  end
  -- approach lights onto their light planes (once, now every ground height is in)
  for _, sys in ipairs(a.systems or {}) do lightPlane(sys) end
  -- objects, a few between pauses; sets' lights showing their side from the start
  a.alsGen = als.gen                       -- (a mode change during the build: switchSides redoes them after)
  a.forest, a.items = takeForest(), {}
  local mat, p = MatrixF(true), vec3()
  local cam = core_camera.getPosition()
  local cost = 0
  for i, l in ipairs(a.lights) do
    if cost >= OBJ_YIELD then
      -- (the share done, for the scheduler's pacing: making objects is most of a build's work)
      api, cost = pauseJob(false, 0.5 + 0.5 * i / #a.lights), 0
      cam = core_camera.getPosition()
    end
    cost = cost + ((l.set or l.papi) and STATIC_COST or 1)
    p:set(l.x, l.y, l.z)
    if l.set or l.papi then
      local o = takeStatic(l.colour)
      o:setPosition(p)
      o.scale = vec3(CFG.halo, CFG.halo, CFG.halo)
      local hidden = true                  -- (a PAPI's beam or a flasher shows it from the next frame)
      if l.set and not l.flash then
        local s = a.sets[l.set]
        if s.outside == nil then s.outside = outsideOf(s, cam) end
        hidden = setHidden(a, l)
      end
      o.hidden = hidden
      l.obj, l.hid, l.shown, l.rgb = o, hidden, false, nil
      if l.papi then a.papis = (a.papis or 0) + 1 end
    else
      mat:setPosition(p)
      a.items[#a.items + 1] = a.forest:getData():createNewItem(getItemData(l.colour), mat, CFG.halo)
    end
  end
  a.built = true
  local systems, tallest, steepest = {}, 0, 0
  for _, g in ipairs(a.flash or {}) do systems[g.kind] = (systems[g.kind] or 0) + 1 end
  for _, sys in ipairs(a.systems or {}) do
    tallest, steepest = math.max(tallest, sys.tallest or 0), math.max(steepest, sys.slope or 0)
  end
  log('I', string.format('lights: %s built, %d lights (%d steady, %d sets, %d PAPI units; ends with ALSF-2 %d, ' ..
    'MALSR %d, REIL %d; light planes: tallest mast %.1f m, steepest +%.1f %%)', a.ident, #a.lights, #a.items, #a.sets,
    a.papis or 0, systems.sfl or 0, systems.rail or 0, systems.reil or 0, tallest, steepest * 100))
end

-- hand airport a's build to the scheduler, due by its distance (nearer first)
function startBuild(a)
  local ok, why = scheduler.add({ id = 'lights:' .. a.ident, name = 'lights build', pace = true,
    inS = math.max(BUILD_DUE_MIN_S, (a.dist or 0) / APPROACH_MPS),
    co = function() build(a) end,
    onError = function(e)
      log('E', 'lights: building ' .. a.ident .. ': ' .. tostring(e))
      if airports[a.ident] == a then dropAirport(a) end
      unlit[a.ident] = true                -- (not tried again until our code reloads)
    end })
  if not ok then log('E', 'lights: building ' .. a.ident .. ': ' .. tostring(why)); airports[a.ident] = nil end
end

-- each frame: per set, which side of its line the camera is on; its lights switched only when that changes (or the
-- ALSF-2's mode does: its 'full' lights only at 3/4 mile or less). Flashers are updateFlashers'.
local function switchSides()
  local cam = core_camera.getPosition()
  for _, a in pairs(airports) do
    if a.built and a.lights then
      local changed = a.alsGen ~= als.gen
      a.alsGen = als.gen
      for _, s in ipairs(a.sets) do
        local outside = (cam.x - s.x) * s.nx + (cam.y - s.y) * s.ny > 0
        if outside ~= s.outside then s.outside, changed = outside, true end
      end
      if changed then
        for _, l in ipairs(a.lights) do
          if l.obj and l.set and not l.flash then
            -- (only the ones that change: each switch is engine work, and after a rebase or a mode change most stay)
            local h = setHidden(a, l)
            if h ~= l.hid then l.obj.hidden, l.hid = h, h end
          end
        end
      end
    end
  end
end

-- each frame: which flashers are lit. A sequence (ALSF-2 / RAIL) fires its flashers one after another, farthest first,
-- SFL.stepS apart, twice a second; REIL both at once. Shown only while on (approach lights' flashers under 3 miles,
-- REIL with the runway lights) and seen from the approach side. A flash stays lit SFL.holdS, or one frame if longer.
local lastDt = 0
local function updateFlashers()
  local hold = math.max(SFL.holdS, lastDt * 1.05)
  for _, a in pairs(airports) do
    if a.built and a.flash then
      for _, g in ipairs(a.flash) do
        local on = (g.kind == 'reil' and lightsOn or g.kind ~= 'reil' and als.sfl) and a.sets[g.set].outside == true
        local list = (g.kind == 'sfl' and not als.full) and g.ssalr or g.full
        local ph = (flashT + g.offset) % (g.sync and SFL.reilPeriodS or SFL.periodS)
        for _, l in ipairs(g.full) do l.want = false end
        if on then
          for j, l in ipairs(list) do
            local start = g.sync and 0 or (j - 1) * SFL.stepS
            l.want = ph >= start and ph < start + hold
          end
        end
        for _, l in ipairs(g.full) do
          if l.obj and l.want ~= l.shown then l.obj.hidden = not l.want; l.shown = l.want end
        end
      end
    end
  end
end

-- the beam's intensity (relative to its centre) at az deg across and el deg above / below the transition: between
-- Figure 3-1's contours by where the point lies, 0 past the last one's fade
local function beamFactor(az, el)
  local prevS, prevI = nil, nil
  for i, c in ipairs(BEAM) do
    local s = ((az / c[1]) ^ 4 + (el / c[2]) ^ 4) ^ 0.25   -- 1 on the contour
    if s <= 1 then
      if not prevS then return c[3] end
      local t = (prevS - 1) / (prevS - s)                  -- 0 on the outer contour, 1 on this one
      return prevI + t * (c[3] - prevI)
    end
    prevS, prevI = s, c[3]
    if i == #BEAM then
      return c[3] * math.max(0, 1 - (s - 1) / (BEAM_FADE - 1))
    end
  end
  return 0
end

-- how bright (0-1, against the beam's centre) the part of the beam with relative intensity rel looks at distance d:
-- the same rule as the materials (lightBrightness), so the beam's edge both looks dimmer and fades out sooner
local function seen(rel, d)
  if rel <= 0 or not papiNow then return 0 end
  local floor = papiFloor(d, papiNow.day, papiNow.vis)
  local full = lightBrightness(papiNow.I, d, papiNow.Et, papiNow.vis, floor)
  if full <= 0 then return 0 end
  return math.min(1, lightBrightness(papiNow.I * rel, d, papiNow.Et, papiNow.vis, floor) / full)
end

-- each frame: every PAPI unit's colour and brightness from where the camera is in its beam, written only on a change
local function updatePapi()
  local cam = core_camera.getPosition()
  local w, r = COLOURS.white, COLOURS.red
  for _, a in pairs(airports) do
    if a.built and a.papis then
      for _, l in ipairs(a.lights) do
        local u = l.papi
        if u and l.obj then
          local dx, dy, dz = cam.x - l.x, cam.y - l.y, cam.z - l.z
          local along = dx * u.ax + dy * u.ay
          local rgb = nil
          if along > 0 then                                 -- (in front: the beam points along the approach)
            local h = math.sqrt(dx * dx + dy * dy)
            local d = math.max(1, math.sqrt(h * h + dz * dz))
            local az = math.deg(math.atan2(math.abs(dx * u.ay - dy * u.ax), along))
            local el = math.deg(math.atan2(dz, h)) - u.aim  -- above (+) or below the transition
            local beam = beamFactor(az, math.abs(el))
            if beam > 0 then
              local t = math.max(0, math.min(1, el * 60 / PAPI.bandMin + 0.5))   -- 0 red .. 1 white
              local fw = t * seen(beam, d)                                      -- the white part
              local fr = (1 - t) * seen(beam * PAPI.redRel, d)                   -- the red part
              rgb = { w[1] * fw + r[1] * fr, w[2] * fw + r[2] * fr, w[3] * fw + r[3] * fr }
              if rgb[1] + rgb[2] + rgb[3] < 0.003 then rgb = nil end
            end
          end
          if not rgb then
            if l.shown then l.obj.hidden = true; l.shown = false end
          else
            local o = l.rgb
            if not o or math.abs(o[1] - rgb[1]) + math.abs(o[2] - rgb[2]) + math.abs(o[3] - rgb[3]) > 0.01 then
              l.obj:setField('instanceColor', 0, string.format('%.4f %.4f %.4f 1', rgb[1], rgb[2], rgb[3]))
              l.obj:updateInstanceRenderData()   -- (the field alone changes nothing on screen, QUIRKS)
              l.rgb = rgb
            end
            if not l.shown then l.obj.hidden = false; l.shown = true end
          end
        end
      end
    end
  end
end

-- ---- interface (beamngFlight_core) ----------------------------------------------------------------------------------

-- the materials before any shape that uses them loads (dark until the first brightness pass)
local function darkMaterials()
  for kind, K in pairs(KINDS) do
    for k = 0, K.curve.levels - 1 do written['bnfLight_' .. kind .. '_L' .. k] = nil; setBrightness(kind, k, 0) end
  end
end

function M.init(logFn, airportsModule)
  log = logFn or log
  A = airportsModule
  initCurve(CURVE)
  initCurve(BRIGHT_CURVE)
  darkMaterials()
  local ok, err = pcall(adopt)
  if not ok then log('E', 'lights: adopting the last load\'s objects: ' .. tostring(err)) end
end

-- the level ended (leaving BeamNG.Earth for another map, or reloading it): the game deletes everything in the scene,
-- so every object we hold is gone and touching one errors ("an object that no longer exists"). Forget them all; the
-- next level starts from nothing, as on a fresh load. (#12: back on BeamNG.Earth after a grid map, lights stayed in
-- error.)
function M.levelEnded()
  for id in pairs(airports) do scheduler.cancel('lights:' .. id) end
  scheduler.cancel('lights:removals'); scheduler.cancel('lights:brightness')
  group, itemData, forestPool, forestN, staticPool, removals = nil, {}, {}, 0, {}, {}
  airports, unlit, written, refreshIn, materialsIn = {}, {}, {}, 0, 0
  night, lightsOn, papiNow = false, false, nil
  als = { on = false, sfl = false, full = false, gen = 0 }
  setStatus('inactive', 'no level')
end

-- a level loaded: the materials again, dark, before any light shape uses them
function M.levelStarted()
  darkMaterials()
end

function M.update(dtReal, dtSim)
  local api = earth()
  if not api then return setStatus('inactive', 'no BeamNG.Earth (API 1.13 or later)') end
  if not (api.ready and api.ready()) or (api.rebasing and api.rebasing()) then
    return setStatus('inactive', 'BeamNG.Earth not ready')
  end
  if not (A and A.ready()) then return setStatus('inactive', 'airports not loaded') end
  if not scenetree.MissionGroup then return setStatus('inactive', 'no level') end
  groundBudget = math.min(CFG.groundPerS, groundBudget + CFG.groundPerS * dtReal)
  refreshIn = refreshIn - dtReal
  if refreshIn <= 0 then refreshIn = CFG.refreshS; refresh(api) end
  materialsIn = materialsIn - dtReal
  if materialsIn <= 0 then materialsIn = CFG.materialsS; updateMaterials(api) end
  switchSides()
  updatePapi()
  lastDt = dtSim or dtReal
  flashT = (flashT + lastDt) % 3600   -- (game time: paused, they stop; wrapped to keep precision)
  updateFlashers()
  setStatus('ok', nil)
end

-- BeamNG.Earth moved the world's origin: every light to the same real place in the new frame (exact,
-- api.fromOldFrame); TSStatics moved, Forest items made again in a fresh Forest (the old one emptied in batches)
-- LATER: with rebases every ~8 km that's ~2400 item changes a minute near a big airport. Counts stayed flat over five
-- rebases (2026-12-06), but BeamNG.Earth saw frames slow after heavy Forest churn (trees.lua); if a long flight shows
-- it, move each Forest with the rebase's transform instead (setPosRot, as trees.lua does) and place later items in
-- its frame.
-- LATER (#111): all of this runs in the rebase's one frame, outside the frame scheduler: every built airport's
-- TSStatics moved and its Forest items remade (~5 us each, plus the moves: a few ms near a big airport, not measured
-- in flight yet). Measure it on the dev page's chart across a rebase; if it spikes, make the remake a job per airport
-- (until it's done the old Forest's lights stand off by the rebase's shift, so hide or empty it first), or, cheaper,
-- move the Forest itself as the LATER above says, which leaves no items to remake.
function M.rebased()
  local api = earth()
  if not api then return end
  for id, a in pairs(airports) do
    if not a.built then
      dropAirport(a)                       -- (planned again at the next refresh, in the new frame)
    else
      for _, l in ipairs(a.lights) do
        local x, y, z = api.fromOldFrame(l.x, l.y, l.z)
        if not x then dropAirport(a); break end
        l.x, l.y, l.z = x, y, z
        if l.obj then l.obj:setPosition(vec3(x, y, z)) end
        if l.papi then
          local ax, ay = api.fromOldFrameDir(l.papi.ax, l.papi.ay, 0)
          if ax then l.papi.ax, l.papi.ay = ax, ay end
        end
      end
      if airports[id] then
        for _, s in ipairs(a.sets) do
          s.x, s.y = api.fromOldFrame(s.x, s.y, 0)
          local nx, ny = api.fromOldFrameDir(s.nx, s.ny, 0)
          if nx then s.nx, s.ny = nx, ny end
          s.outside = nil
        end
        local old, oldItems = a.forest, a.items
        a.forest, a.items = takeForest(), {}
        local fd = a.forest:getData()
        local mat, p = MatrixF(true), vec3()
        for _, l in ipairs(a.lights) do
          if not (l.set or l.papi) then
            p:set(l.x, l.y, l.z)
            mat:setPosition(p)
            a.items[#a.items + 1] = fd:createNewItem(getItemData(l.colour), mat, CFG.halo)
          end
        end
        releaseForest(old, oldItems)
      end
    end
  end
  refreshIn = 0
end

-- turned off (our code unloading): everything dark and hidden; what can't be removed now (Forest items) the next load
-- adopts and clears
function M.stop()
  for kind, K in pairs(KINDS) do
    for k = 0, K.curve.levels - 1 do pcall(setBrightness, kind, k, 0) end
  end
  for _, a in pairs(airports) do
    for _, l in ipairs(a.lights or {}) do if l.obj then pcall(function() l.obj.hidden = true end) end end
  end
end

-- a runway end's PAPI bar (for the dev tools' camera): its middle, beam direction (toward the approach) and the units'
-- aims (deg), from the one nearest the runway; nil when not built
function M.papiBar(ident, endId)
  local a = airports[ident]
  if not (a and a.built) then return nil end
  local bar = nil
  for _, l in ipairs(a.lights) do
    if l.papi and l.papi.endId == endId then
      bar = bar or { x = 0, y = 0, z = 0, ax = l.papi.ax, ay = l.papi.ay, aims = {} }
      bar.x, bar.y, bar.z = bar.x + l.x, bar.y + l.y, bar.z + l.z
      bar.aims[#bar.aims + 1] = l.papi.aim
    end
  end
  if bar then local n = #bar.aims; bar.x, bar.y, bar.z = bar.x / n, bar.y / n, bar.z / n end
  return bar
end

function M.status()
  local n, lights = 0, 0
  for _, a in pairs(airports) do
    if a.built then n = n + 1; lights = lights + #(a.lights or {}) end
  end
  return { state = status.state, reason = status.reason, airports = n, lights = lights, on = lightsOn,
    papiDay = papiDay, approach = als.on, flashers = als.sfl, alsf2Full = als.full, testVisM = visOverride }
end

-- a test visibility (m) in place of the weather's, for the dev tools (flashers, the ALSF-2's mode, the steps); nil to
-- go back to the weather. Takes effect at the next brightness pass (within CFG.materialsS).
function M.setTestVisibility(m)
  visOverride = tonumber(m)
  materialsIn = 0
  log('I', 'lights: test visibility ' .. (visOverride and string.format('%.0f m', visOverride) or 'off'))
end

return M
