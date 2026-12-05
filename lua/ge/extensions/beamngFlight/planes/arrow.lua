-- Avro Arrow (vehicle 'arrow', mod arrow.zip). No airplaneSurfaces: its own controller, dm_aircraft, drives
-- electrics.aileron / elevator (gradually from keys by default, directly from an axis) unless its *Axis flags say an
-- axis has them; with the flags set it leaves them alone, so we hold them and drive them. Its key bindings set
-- elevatorInput = +VALUE for "elevator up": pitchSign 1 (unverified in flight). Starting values, to be tuned in game
-- (fields: default.lua; notes: arrow.md).
-- Throttle: dm_aircraft's electrics.aircraft_throttle (0.01..0.99; above 0.95 is afterburner), moved by its controller's
-- `throttle` field (+1 / -1 while a key is held).
return {
  name = 'Avro Arrow',
  controls = {
    roll = 'aileron', pitch = 'elevator', held = true,
    controller = 'dm_aircraft', holdFields = { 'aileronAxis', 'elevatorAxis' },
    pilotFields = { 'aileronInput', 'elevatorInput' },
  },
  throttle = { lever = { 'aircraft_throttle' }, min = 0.01, max = 0.99, controller = 'dm_aircraft', pilotFields = { 'throttle' } },
  rollSign = 1,
  pitchSign = 1,
  gains = {
    roll = { kp = 0.010, ki = 0.003, kd = 0.003 },
    pitch = { kp = 0.025, ki = 0.010, kd = 0.006 },
    vs = { kp = 1.0 },
    speed = { kp = 1.0, kd = 3 },
  },
  hdgGain = 1.0,
  altGain = 0.1,
  limits = {
    bank = 25, pitchUp = 15, pitchDown = -10, bankRate = 6, maxVs = 10,
    authority = 0.8, rate = 1.0, integrator = 0.6, override = 0.3,   -- (0.3 / 0.2 ran out: at 280-320 kt it needed
                                                                     -- more up elevator than that, 2026-12-05)
    tripBank = 60, tripPitch = 30, minIas = 70, protectIas = 80, stopIas = 30,
  },
}
