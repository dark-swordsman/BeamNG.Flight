-- Plane profile used when a plane has none of its own (file named after its jbeam model, e.g. aerobatic.lua). Fields:
--   name                    shown in the panel
--   mod                     (optional) the plane mod's page in BeamNG's repository (#89): id (the repository's mod id,
--                           which the game's mod page opens by: core.lua showMod) and resource (the forum's
--                           beamng.com/resources/<resource>/ page, which the guide links; tools/guide.py turns those
--                           links into in-game ones by this table). Both from the mod manager's mods/db.json
--                           (modID, modData.resource_id). suggest = N: listed on the Getting Started panel as a
--                           plane to start with, in N's order (core.lua planes).
--   controls                (optional) how this plane takes roll and pitch: the interpretation layer between the
--                           autopilot's standard commands and the plane (lua/vehicle/extensions/beamngFlight/ap.lua).
--                           Omitted: the stock airplaneSurfaces. Fields: roll / pitch / yaw (the electrics to drive;
--                           yaw default 'rudder'), held
--                           (true: nothing rewrites them every frame, e.g. key bindings that set them directly, so
--                           our last addition is taken out first), controller (a vehicle controller by name, for:),
--                           holdFields (its fields set true while engaged, false after), pilotFields (its fields that
--                           show pilot input: over limits.override disconnects), fields (true: roll / pitch name
--                           fields of the controller instead of electrics; needs held), surface (with fields: { roll,
--                           pitch }, the electrics of surfaces that keys leave where they put them: engaging flies on
--                           from there). The yaw damper can't drive fields: no yawSign with them
--   throttle                (optional) the auto-throttle's mapping (SPD; omitted: no SPD for this plane): lever (the
--                           electrics that hold the throttle lever, all set to the same value), min / max (its range,
--                           default 0..1), pilot (electrics that show the pilot moving the throttle), controller +
--                           pilotFields (a controller's fields that do), held (true: nothing but the pilot and SPD
--                           writes the lever, so the lever moving away from where SPD left it is the pilot, e.g. a
--                           throttle axis bound straight to it), rateField (the lever is inside the controller, moved
--                           by this field of it, -1..1 = how fast; lever is then only read) with axisField (its field
--                           a throttle axis sets, used instead when not 0) and axisMax (max while on that axis, where
--                           the plane scales it; omitted: max). Moving the throttle disconnects SPD only.
--   gains.speedHold         (optional) SPD: kp (throttle per m/s of IAS error), ki (per m/s-second); default 0.04 / 0.008;
--                           kd (per m/s² of the smoothed speed trend), default 0.08
--   rollSign, pitchSign     the electrics sign that rolls right / raises the nose (pitchSign nil: vertical modes off,
--                           since the wrong sign would dive instead of climb)
--   yawSign                 the electrics sign that yaws the nose right; nil: no yaw damper (the rudder left alone),
--                           until a plane's sign is checked in flight (#4)
--   yawRefIas               m/s: the yaw damper's gains apply up to this airspeed and fall as (yawRefIas / IAS)^2 above
--                           it (the rudder's bite grows with the square of the speed); default limits.minIas
--   gains.yaw               the yaw damper and turn coordinator (lua/vehicle/extensions/beamngFlight/ap.lua): kr (rudder
--                           per deg/s of washed-out yaw rate), ks (rudder per degree of sideslip), washout (s, the yaw
--                           rate's high-pass); default 0.05 / 0.05 / 2
--   gains.roll / .pitch     kp (per degree of error), ki (per degree-second), kd (per degree/s of rate); commands are
--                           fractions of full control travel
--   gains.vs.kp             degrees of extra pitch per m/s of vertical speed error
--   gains.flc               (optional) FLC: the pitch target is the current pitch plus kp degrees per m/s of IAS above
--                           the bug plus kd seconds of the IAS trend; default kp 0.5 / kd 3 (ap.lua)
--   gains.speed.kp / .kd    low speed protection: pitch cap of kp degrees per m/s of speed above limits.protectIas,
--                           predicted kd seconds ahead on the current speed trend (nose down when short of it)
--   hdgTau                  (optional) HDG / NAV roll-out time constant, s: the heading error shrinks to about a third
--                           every hdgTau seconds, at any speed (the bank scales with true airspeed); default 6 (#128)
--   altGain                 m/s of vertical speed per metre of altitude error (ALT)
--   limits                  bank / pitchUp / pitchDown (targets, deg), bankRate (deg/s the bank target may change),
--                           maxVs (m/s, ALT), authority (largest command), yawAuthority (largest rudder command,
--                           default 0.3), rate (command change per second),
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
  altGain = 0.1,
  limits = {
    bank = 20, pitchUp = 12, pitchDown = -8, bankRate = 6, maxVs = 4,
    authority = 0.4, rate = 1.0, integrator = 0.2, override = 0.3,
    tripBank = 60, tripPitch = 30, minIas = 25, protectIas = 30, stopIas = 13,
  },
}
