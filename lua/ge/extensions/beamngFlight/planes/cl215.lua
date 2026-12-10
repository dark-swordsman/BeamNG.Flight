-- Canadair CL-215 (vehicle 'cl215'). Its "pitch up" input sends a positive elevator: pitchSign +1. Heavy and slow
-- to respond: larger gains and authority. Flown and kept as is 2026-12-04 (#2; fields: default.lua).
return {
  name = 'Canadair CL-215',
  mod = { id = 'MP1FNK6XS', resource = 34582, suggest = 2 },
  rollSign = 1,
  pitchSign = 1,
  gains = {
    roll = { kp = 0.03, ki = 0.006, kd = 0.012 },
    pitch = { kp = 0.05, ki = 0.012, kd = 0.02 },
    vs = { kp = 0.8 },
    speed = { kp = 1.0, kd = 2.5 },
  },
  hdgTau = 8,   -- a gentler roll-out than the default 6 s (was hdgGain 0.8, about 10 s at its cruise; #128)
  altGain = 0.08,
  limits = {
    bank = 20, pitchUp = 12, pitchDown = -8, bankRate = 4, maxVs = 4,
    authority = 0.6, rate = 1.0, integrator = 0.5, override = 0.3,
    tripBank = 50, tripPitch = 25, minIas = 40, protectIas = 45, stopIas = 20,
  },
}
