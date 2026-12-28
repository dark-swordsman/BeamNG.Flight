-- Sukhoi Su-35 (vehicle 'su35', mod su35.zip from the BeamNG forum, #176). Its own controller, su35controller, takes the
-- stick as its fields elevatoraxis / aileronaxis (the keys' fields at 0), scales it with speed, adds its own damping and
-- angle of attack limiter, and moves tail, ailerons, canards and nozzles: we fly it as a pilot's stick would. "Push
-- stick" / "Pull stick": elevator_down (the down arrow, pull) is +VALUE: pitchSign 1; "Bank right" -VALUE: rollSign -1
-- (fields: default.lua; notes: su35.md).
-- Throttle: the lever is inside the controller (electrics.ThrottleaxisL shows the left one; both move together), moved
-- by its `throttle` field from the keys; a throttle axis sets Throttleaxis, which then goes first. Above 1 is the
-- afterburner: SPD stays below it.
return {
  name = 'Sukhoi Su-35',
  controls = {
    roll = 'aileronaxis', pitch = 'elevatoraxis', held = true, controller = 'su35controller', fields = true,
    pilotFields = { 'aileron', 'elevator' },
  },
  throttle = {
    lever = { 'ThrottleaxisL' }, max = 0.99, controller = 'su35controller', rateField = 'throttle',
    axisField = 'Throttleaxis', axisMax = 0.9,   -- (the plane multiplies the axis by 1.1)
  },
  rollSign = -1,
  pitchSign = 1,
  gains = {
    roll = { kp = 0.012, ki = 0.0008, kd = 0.004 },
    -- a third of the stick already pitches it at 30 deg/s: with the Arrow's gains (pitch kp 0.025, vs 1.0) it porpoised
    -- +-12 deg every 2.4 s (2026-12-27)
    pitch = { kp = 0.010, ki = 0.004, kd = 0.006 },
    vs = { kp = 0.2 },
    speed = { kp = 1.0, kd = 3 },
  },
  altGain = 0.1,
  limits = {
    bank = 30, pitchUp = 15, pitchDown = -10, bankRate = 6, maxVs = 10,
    authority = 0.6, rate = 1.5, integrator = 0.4, override = 0.3,
    tripBank = 60, tripPitch = 30, minIas = 70, protectIas = 80, stopIas = 30,
  },
}
