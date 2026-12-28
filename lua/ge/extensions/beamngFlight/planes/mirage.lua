-- Dassault Mirage 2000 (vehicle 'mirage', mod mirage.zip, #78). Its airplaneSurfaces is commented out: the bindings set
-- electrics.elevator / aileron / rudder directly and nothing rewrites them (held); mirage_lua.lua mixes them into the
-- elevons (elevon = elevator +- aileron + trim). "Elevator Up" sets elevator = -VALUE: pitchSign -1; "Ailerons Right"
-- aileron = +VALUE: rollSign 1. No tail: the elevons do both, and hold up elevator in level flight (fields: default.lua;
-- notes: mirage.md).
-- Throttle: mirage_lua.lua keeps the lever in electrics.throttlemirage (0..1), moved by throttleup / throttledown from
-- the keys; a throttle axis writes throttlemirage directly.
return {
  name = 'Mirage 2000',
  mod = { id = 'MJV62DXAF', resource = 36075 },
  controls = { roll = 'aileron', pitch = 'elevator', held = true },
  throttle = { lever = { 'throttlemirage' }, pilot = { 'throttleup', 'throttledown' }, held = true },
  rollSign = 1,
  pitchSign = -1,
  gains = {
    roll = { kp = 0.010, ki = 0.003, kd = 0.003 },
    pitch = { kp = 0.025, ki = 0.010, kd = 0.006 },
    vs = { kp = 1.0 },
    speed = { kp = 1.0, kd = 3 },
    -- SPD: a lot of thrust (300 kt needs a fifth of the lever) behind an engine that takes seconds to follow: the
    -- default gains overshot a 30 kt change by 35 kt (2026-12-27)
    speedHold = { kp = 0.015, ki = 0.001, kd = 0.06 },
  },
  altGain = 0.1,
  limits = {
    bank = 30, pitchUp = 15, pitchDown = -10, bankRate = 6, maxVs = 10,
    authority = 0.8, rate = 1.5, integrator = 0.6, override = 0.3,
    tripBank = 60, tripPitch = 30, minIas = 70, protectIas = 80, stopIas = 30,
  },
}
