# Troubleshooting

## Nothing shows

- **The app isn't on your screen.** With BeamNG.Earth, check that the **BeamNG.Flight** layout is the one in use;
  elsewhere, add the app by hand. See [Getting started](getting-started.md#put-the-instruments-on-screen).
- **You hid it.** Press **Alt+0**, or the game's Alt+U if the whole UI is gone.
- **"Waiting for beamngFlight_core…"** on the PFD: the mod's game-side code isn't running. Check that the mod is
  enabled in the game's mod manager, then look in the log (below).

## The status line

The bottom line of the PFD lists where the mod gets its data, each with a dot:

- **green**: working;
- **amber**: *inactive*, with the reason after the name;
- **red**: an error, with the message.

Inactive is often normal. Some common ones:

| Shows | Means |
|---|---|
| BeamNG.Earth: not loaded / not in the BeamNG.Earth level | You're not on BeamNG.Earth. The mod falls back to the plain map ("World") |
| BeamNG.Earth: rebasing | BeamNG.Earth is moving its world origin; it clears in a moment |
| BeamNG.Earth: following the camera (map open?) | The game's big map or free camera is open |
| Plane probe: no vehicle | You're not in a vehicle |
| Plane probe: no data from the vehicle | The plane's side is (re)loading, e.g. after Ctrl+R; it should clear in a few seconds |

A part that's broken shows its error here and in the log, and the other parts keep working.

## The autopilot won't do what I ask

The message line under the autopilot panel's buttons says why. The common ones:

- **"this vehicle's controls aren't known"**: the plane has its own controls and no profile, so only the instruments and
  the map work. See [Planes](planes.md#which-planes-work).
- **"vertical modes need a profile for …"**: the plane has no profile. See
  [Planes](planes.md#what-a-plane-without-a-profile-gets).
- **"too slow to engage"**: speed up first.
- **"NAV: no active leg"**: set a direct-to or a flight plan on the MFD first.
- **"VS / FLC: the altitude bug is at the current altitude"**: set the altitude bug first.
- **"off (pilot input)"**: you moved the stick. On a gamepad or joystick, a stick that doesn't rest at centre can do
  this: check its deadzone in Options > Controls.

More in [The autopilot](autopilot.md#protection-and-disconnects).

## Not on BeamNG.Earth

The mod is made for BeamNG.Earth. On other maps it uses the map's own coordinates: altitude is height in the map and
north is the map's +Y. So:

- The PFD and the autopilot work. The PFD marks this with `(world)` under the altitude tape and `WORLD` next to the
  heading, both amber, and the status line shows BeamNG.Earth amber: "not in the BeamNG.Earth level".
- There's no real position, so the moving map and the nearest airports say "no position: needs BeamNG.Earth", and
  the navigator shows "no position" instead of guiding along a flight plan.
- There's no radar altitude, no base map and no airport lights.
- The mod's screen layout belongs to the BeamNG.Earth level, so on another map add the app yourself (see
  [Getting started](getting-started.md#put-the-instruments-on-screen)).

## The log

The game writes `beamng.log` in its user folder (next to `mods/` and `settings/`). The mod's lines contain
`beamngFlight`, so search for that. When something goes wrong, the lines just before it usually say why.

## Reporting a problem

[Open an issue](https://github.com/dark-swordsman/BeamNG.Flight/issues/new?template=bug_report.yml) with:

- the versions from the MFD's **SYS > STATUS** (game, BeamNG.Earth, this mod);
- the plane;
- what you did, what you expected and what happened;
- the `beamngFlight` lines from `beamng.log`.

A screenshot helps too.
