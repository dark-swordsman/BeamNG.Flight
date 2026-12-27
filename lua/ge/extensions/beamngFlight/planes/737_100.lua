-- Boeing 737-100 (vehicle '737_100', mod bcnz_737_100.zip from the BeamNG forum). No airplaneSurfaces: lift comes
-- from jbeam triangle aero, and its input_actions.json sets electrics.roll / pitch / yaw straight from the bindings;
-- the control surface hydros read roll / pitch / yaw_smoother and nothing rewrites them every frame (held), like the
-- Spitfire. "Ailerons Right" sets roll = +VALUE: rollSign 1. The action titled "Pitch Up" (named pitch_down) sets
-- pitch = -VALUE: pitchSign -1. The mod's action names and titles disagree, so both signs are unverified in flight.
-- Starting values, to be tuned in game: an airliner, heavier and slower to answer than our other planes, with a slow
-- elevator (hydro inRate 0.5) (fields: default.lua; notes: 737_100.md; #113).
-- Throttle: boe_lua.lua keeps the lever in electrics.throttle737 (0..1) and copies it to throttle every frame (0 in
-- reverse thrust), moved by throttleup / throttledown from the keys; a throttle axis writes throttle737 directly, so
-- the lever is held: moving the axis disconnects SPD.
return {
  name = 'Boeing 737-100 (experimental)',
  -- "Yaw Right" sets yaw = +VALUE: yawSign 1 (#4); its rudder hydros read yaw_smoother, a smoothed copy of yaw. yaw also
  -- steers the nose wheel (boe_lua.lua: steer = yaw), on the ground only, where the autopilot is off.
  controls = { roll = 'roll', pitch = 'pitch', yaw = 'yaw', held = true },
  throttle = { lever = { 'throttle737' }, pilot = { 'throttleup', 'throttledown' }, held = true },
  rollSign = 1,
  pitchSign = -1,
  yawSign = 1,
  yawRefIas = 85,   -- m/s (165 kt): the yaw damper's gains as below up to this speed, scaled by (85 / IAS)^2 above,
                    -- the A300-600's schedule (docs/references/autopilot.md)
  gains = {
    -- ki 0.004 overshot a 25 deg bank to about 30-33 (2026-12-10). kp 0.012 / ki 0.002 / kd 0.004 lagged the bank
    -- target by 4-5 deg rolling out, so the integrator wound up and carried the bank past it: the plane hung 3 deg
    -- short of the heading for 10-15 s and overshot 25 deg to 29 rolling in. More kp, less ki: no overshoot (#122)
    roll = { kp = 0.03, ki = 0.001, kd = 0.006 },
    pitch = { kp = 0.03, ki = 0.01, kd = 0.008 },
    vs = { kp = 1.0 },
    speed = { kp = 1.0, kd = 3 },   -- (the low speed protection, not SPD)
    -- FLC (speed on pitch). The defaults (kp 0.5, kd 3) kept the climb swinging, pitch -4 to +13 deg every ~24 s, IAS
    -- -14 / +8 kt off the bug, never settling (test pilot, dev/testplans/737-flc.json, #137). Less proportional, much
    -- more trend: after a 20 kt bug change the swing dies out in ~100 s, then IAS within 1 kt. Interim: the law itself
    -- double-integrates the speed error, which this slow airframe shows most (#168); retune after that.
    flc = { kp = 0.15, kd = 16 },
    -- SPD (auto-throttle). The engines follow the lever with a lag of about 3.5 s and thrust rises steeply with rpm,
    -- so the default gains (kp 0.04, ki 0.008, kd 0.08) swung the speed with a ~50 s period and 10-15 kt overshoot.
    -- Picked in a simulator fitted to the step-test recordings (#122): more proportional, less integral. Interim until
    -- SPD targets engine speed (N1) instead of the lever (#127); retune after that.
    speedHold = { kp = 0.12, ki = 0.004, kd = 0.1 },
    yaw = { kr = 0.1, ks = 0, washout = 2 },
  },
  altGain = 0.1,
  limits = {
    -- airliner-like: gentle bank and bank rate, small vertical speeds. Speeds (m/s) from the mod's published ones:
    -- stall 115 kt, takeoff 140 kt, cruise 200 kt. minIas 57 = 110 kt (dark, 2026-12-10: 140 kt refused to engage at
    -- 133 kt mid-test; protectIas still guards the vertical modes). protectIas 67 = 130 kt, about 1.13 x stall: the
    -- vertical modes give way to speed below it. Deliberately thin (dark, 2026-12-10): at 146 kt (1.25 x stall) the
    -- protection held the nose at about 4 deg at 10,000 ft, where full throttle only makes about 146 kt (thrust lapses
    -- with height), so the plane couldn't climb. A bank raises the stall speed (about 1.08 x at 30 deg) and the mod's
    -- stall is untested, so raise this again if it gets close. Flight data: 737_100/.
    -- Low speed test (2026-12-10, #122, dev/testplans/737-lowspeed.json, 8,000 ft, 37,974 kg, clean): idle in ALT, the
    -- protection held 131-137 kt and let the plane descend (~1,500 ft/min, ~2,000 in a 25 deg turn); no stall. What
    -- runs out there is the elevator, not the wing: at 132 kt the AoA is only 5.5-6 deg with the elevator pinned at
    -- the 0.9 authority ("elevator at its limit"), so this airframe can't be held much slower whatever protectIas says.
    -- A real 737-100 stalls nearer 105 kt clean (dark, 2026-12-10; not yet from a document), and trims with its
    -- whole stabilizer, which this mod lacks: a flight model limit (docs/feature-specs/flight-model.md, #113).
    bank = 25, pitchUp = 12, pitchDown = -8, bankRate = 3, maxVs = 8,
    -- No pitch trim in the mod (none of its input actions), so the steady nose-up elevator has to come from us, as on
    -- the Arrow: 0.5 / 0.3 sat at its limit holding 2-3 deg of pitch at 155 kt (2026-12-10)
    authority = 0.9, yawAuthority = 0.3, rate = 1.0, integrator = 0.8, override = 0.3,
    tripBank = 45, tripPitch = 25, minIas = 57, protectIas = 67, stopIas = 30,
  },
}
