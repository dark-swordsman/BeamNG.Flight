-- Spitfire (vehicle 'jgbspitfire', mod jgbspitfire.zip). No flight controller: its key bindings set electrics.roll /
-- pitch / yaw directly and its hydros read those, so nothing rewrites them every frame (held). "Elevators Up" sets
-- pitch = -VALUE: pitchSign -1; "Ailerons Right" roll = +VALUE: rollSign 1 (unverified in flight). Starting values,
-- to be tuned in game (fields: default.lua; notes: jgbspitfire.md).
-- Throttle: spitfire_lua.lua keeps the lever in electrics.throttlespit (copied to throttle), moved by throttleup /
-- throttledown from the keys.
return {
  name = 'Spitfire',
  mod = { id = 'MA94BNHKU', resource = 31314 },
  controls = { roll = 'roll', pitch = 'pitch', held = true },
  throttle = { lever = { 'throttlespit', 'throttle' }, pilot = { 'throttleup', 'throttledown' } },
  rollSign = 1,
  pitchSign = -1,
  gains = {
    roll = { kp = 0.012, ki = 0.004, kd = 0.003 },
    pitch = { kp = 0.03, ki = 0.012, kd = 0.006 },
    vs = { kp = 1.0 },
    speed = { kp = 1.0, kd = 3 },
  },
  hdgGain = 1.0,
  altGain = 0.1,
  limits = {
    bank = 25, pitchUp = 15, pitchDown = -10, bankRate = 8, maxVs = 6,
    authority = 0.35, rate = 1.5, integrator = 0.25, override = 0.3,
    tripBank = 60, tripPitch = 30, minIas = 40, protectIas = 45, stopIas = 20,
  },
}
