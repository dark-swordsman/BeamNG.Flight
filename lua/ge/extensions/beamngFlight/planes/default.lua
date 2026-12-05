-- Plane profile used when a plane has none of its own (file named after its jbeam model, e.g. aerobatic.lua). Fields:
--   name                    shown in the panel
--   rollSign, pitchSign     the electrics sign that rolls right / raises the nose (pitchSign nil: vertical modes off,
--                           since the wrong sign would dive instead of climb)
--   gains.roll / .pitch     kp (per degree of error), ki (per degree-second), kd (per degree/s of rate); commands are
--                           fractions of full control travel
--   gains.vs.kp             degrees of extra pitch per m/s of vertical speed error
--   gains.speed.kp / .kd    low speed protection: pitch cap of kp degrees per m/s of speed above limits.protectIas,
--                           predicted kd seconds ahead on the current speed trend (nose down when short of it)
--   hdgGain                 degrees of bank per degree of heading error (HDG)
--   altGain                 m/s of vertical speed per metre of altitude error (ALT)
--   limits                  bank / pitchUp / pitchDown (targets, deg), bankRate (deg/s the bank target may change),
--                           maxVs (m/s, ALT), authority (largest command), rate (command change per second),
--                           integrator (largest integrator term), override (stick input that disconnects),
--                           tripBank / tripPitch (deg: disconnect beyond), minIas (m/s: won't engage below),
--                           protectIas (m/s: the speed the protection holds the vertical modes above), stopIas (m/s: disconnect
--                           below; landed or crashed)
return {
  name = 'generic (lateral only)',
  rollSign = 1,
  pitchSign = nil,
  gains = {
    roll = { kp = 0.015, ki = 0.004, kd = 0.004 },
    pitch = { kp = 0.03, ki = 0.01, kd = 0.008 },
    vs = { kp = 1.0 },
    speed = { kp = 1.0, kd = 3 },
  },
  hdgGain = 1.0,
  altGain = 0.1,
  limits = {
    bank = 20, pitchUp = 12, pitchDown = -8, bankRate = 6, maxVs = 4,
    authority = 0.4, rate = 1.0, integrator = 0.2, override = 0.3,
    tripBank = 60, tripPitch = 30, minIas = 25, protectIas = 30, stopIas = 13,
  },
}
