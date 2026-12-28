-- Antonov AN-22 (vehicle 'an22', mod an22.zip from the BeamNG forum, #176). Its own controller, an22controller, takes the
-- stick as its fields elevatoraxis / aileronaxis (-1..1) and moves the surfaces toward them at full travel in about a
-- second; at 0 the keys' fields move the surfaces instead, and leave them where they are. "Pitch up" is -VALUE:
-- pitchSign -1; "Bank right" -VALUE: rollSign -1 (fields: default.lua; notes: an22.md).
-- Throttle: the lever is inside the controller (electrics.an22throttle shows it), moved by its `throttle` field from the
-- keys; a throttle axis sets Throttleaxis, which then goes first.
return {
  name = 'Antonov AN-22',
  controls = {
    roll = 'aileronaxis', pitch = 'elevatoraxis', held = true, controller = 'an22controller', fields = true,
    surface = { roll = 'aileron', pitch = 'elevator' }, pilotFields = { 'aileron', 'elevator' },
  },
  throttle = { lever = { 'an22throttle' }, controller = 'an22controller', rateField = 'throttle', axisField = 'Throttleaxis' },
  rollSign = -1,
  pitchSign = -1,
  gains = {
    -- ki 0.002 wound up while the bank lagged its target rolling in, and carried it 4 deg past 20 (2026-12-27)
    roll = { kp = 0.04, ki = 0.0008, kd = 0.015 },
    pitch = { kp = 0.04, ki = 0.012, kd = 0.02 },
    vs = { kp = 0.8 },
    speed = { kp = 1.0, kd = 3 },
  },
  hdgTau = 8,
  altGain = 0.08,
  limits = {
    bank = 20, pitchUp = 10, pitchDown = -8, bankRate = 3, maxVs = 6,
    authority = 0.9, rate = 0.8, integrator = 0.8, override = 0.3,
    -- m/s: its own stall warning speed is 54 (empty) and grows with the cargo
    tripBank = 45, tripPitch = 25, minIas = 65, protectIas = 70, stopIas = 30,
  },
}
