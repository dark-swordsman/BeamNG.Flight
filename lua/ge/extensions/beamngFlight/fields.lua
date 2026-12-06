-- The flight state's fields: the contract between sources and everything that reads the state (docs/ARCHITECTURE.md).
-- SI units, angles in degrees. Add fields freely; change one only together with every reader (UI app included).
return {
  ias     = { unit = 'm/s', desc = 'indicated airspeed (forward air-relative speed, density-corrected)' },
  tas     = { unit = 'm/s', desc = 'true airspeed' },
  gs      = { unit = 'm/s', desc = 'ground speed (horizontal)' },
  vs      = { unit = 'm/s', desc = 'vertical speed, up positive' },
  vsCurv  = { unit = 'm/s', desc = 'true vertical speed minus the flat game world\'s (BeamNG.Earth\'s curvature, 0 without it): subtract from a true VS to fly it in the world frame' },
  alt     = { unit = 'm',   desc = 'altitude, very likely MSL with BeamNG.Earth (docs/QUIRKS.md); the world z without it' },
  agl     = { unit = 'm',   desc = 'height of the vehicle\'s position (a point inside the plane) above the terrain; BeamNG.Earth only' },
  ra      = { unit = 'm',   desc = 'radar altitude: agl minus the plane\'s zero (SYS page), so 0 on the wheels once zeroed; not routed, set by core.lua' },
  track   = { unit = 'deg', desc = 'ground track, 0..360 clockwise from north (direction of the ground velocity); absent below ~5 kt' },
  heading = { unit = 'deg', desc = 'heading, 0..360 clockwise from north (true north with BeamNG.Earth)' },
  pitch   = { unit = 'deg', desc = 'pitch, nose up positive' },
  roll    = { unit = 'deg', desc = 'bank, right wing down positive' },
  aoa     = { unit = 'deg', desc = 'angle of attack' },
  slip    = { unit = 'deg', desc = 'sideslip, moving right through the air positive' },
  g       = { unit = 'g',   desc = 'load factor along the plane\'s up' },
  lat     = { unit = 'deg', desc = 'latitude, WGS84' },
  lon     = { unit = 'deg', desc = 'longitude, WGS84' },
}
