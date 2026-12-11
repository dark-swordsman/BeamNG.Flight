-- Strato HMX 920 (vehicle 'aerobatic'). Its "elevator up" input sends a negative elevator: pitchSign -1. Light and
-- quick: small gains. Starting values, to be tuned in game (fields: default.lua).
-- Throttle: its controller (vehicles/aerobatic/lua/controller/aerobatic.lua) keeps electrics.throttle as the lever and
-- moves it by throttle_change from the keys; a throttle axis writes electrics.throttle directly (SPD can't see that).
return {
  name = 'Strato HMX 920',
  mod = { id = 'M6XQZN4L8', resource = 40510, suggest = 1 },
  throttle = { lever = { 'throttle' }, pilot = { 'throttle_change' } },
  -- its rudder hydros read rudder_input (the game's copy of the pilot's raw rudder input, rewritten every frame), not
  -- airplaneSurfaces' rudder (input plus trim); "Rudder Right" sends +VALUE: yawSign 1 (#4)
  controls = { roll = 'aileron', pitch = 'elevator', yaw = 'rudder_input', held = false },
  rollSign = 1,
  pitchSign = -1,
  yawSign = 1,
  yawRefIas = 50,   -- m/s (97 kt): the yaw damper's gains as below up to this speed, scaled by (50 / IAS)^2 above
  gains = {
    roll = { kp = 0.012, ki = 0.004, kd = 0.003 },
    pitch = { kp = 0.03, ki = 0.012, kd = 0.006 },
    vs = { kp = 1.0 },
    speed = { kp = 1.0, kd = 3 },
    yaw = { kr = 0.05, ks = 0.05, washout = 2 },
  },
  altGain = 0.1,
  limits = {
    bank = 25, pitchUp = 15, pitchDown = -10, bankRate = 8, maxVs = 5,
    authority = 0.4, yawAuthority = 0.3, rate = 1.5, integrator = 0.25, override = 0.3,
    tripBank = 60, tripPitch = 30, minIas = 25, protectIas = 30, stopIas = 13,
  },
}
