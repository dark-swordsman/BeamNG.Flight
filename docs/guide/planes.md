# Planes

BeamNG's own physics flies the plane, from the plane mod's own aerodynamics; this mod only adds instruments,
autopilot and navigation. How much works depends on the plane.

## Which planes work

The instruments and the map work in any vehicle. The autopilot also has to know the plane's controls. It does if the
plane uses the game's `airplaneSurfaces` controller, or if the mod has a **profile** for it: a small file describing how
that plane's controls work. Many plane mods have their own controls, so without a profile they fly without the
autopilot.

| Plane (vehicle name) | Instruments | Autopilot lateral (ROL, HDG, NAV) | Vertical (PIT, ALT, VS, FLC) | SPD | YD (yaw damper) |
|---|---|---|---|---|---|
| [Strato HMX 920](https://www.beamng.com/resources/40510/) (`aerobatic`) | ✅ | ✅ | ✅ | ✅ | ✅ |
| [Canadair CL-215](https://www.beamng.com/resources/34582/) (`cl215`) | ✅ | ✅ | ✅ | ❌ (no throttle mapping yet) | ❌ (rudder not checked yet) |
| [Avro Arrow](https://www.beamng.com/resources/2570/) (`arrow`) | ✅ | ✅ | ✅ (runs out of elevator, [#38](https://github.com/dark-swordsman/BeamNG.Flight/issues/38)) | ✅ | ❌ (rudder not checked yet) |
| [Spitfire](https://www.beamng.com/resources/31314/) (`jgbspitfire`) | ✅ | ✅ | ✅ (control signs not yet checked in flight) | ✅ | ❌ (rudder not checked yet) |
| [Boeing 737-100](https://www.beamng.com/threads/boeing-737-100.103858/) (`737_100`), experimental | ✅ | ✅ | ✅ | ✅ | ✅ |
| [Mirage 2000](https://www.beamng.com/resources/36075/) (`mirage`), new | ✅ | ✅ | ✅ | ✅ | ❌ (rudder not checked yet) |
| [Antonov AN-22](https://www.beamng.com/threads/antonov-an-22.110519/) (`an22`), new | ✅ | ✅ | ✅ | ✅ | ❌ |
| [Sukhoi Su-35](https://www.beamng.com/threads/sukhoi-su-35.111758/) (`su35`), new | ✅ | ✅ | ✅ | ✅ (without afterburner) | ❌ (it damps itself) |
| Any other `airplaneSurfaces` plane | ✅ | ✅ | ❌ (no profile) | ❌ (no profile) | ❌ (no profile) |
| Any other plane (its own controls) | ✅ | ❌ (no profile) | ❌ (no profile) | ❌ (no profile) | ❌ (no profile) |

A plane's name links to its mod page. In the game (the MFD's HELP page), clicking it opens the mod in the game's own
mod repository, where you can subscribe to it.

The 737-100 is experimental: its autopilot was tuned on a copy of the plane with more realistic thrust and drag, so it
flies the original less well.

The Mirage, AN-22 and Su-35 have basic support: the autopilot was tuned in scripted test flights in the air, in each
one's standard version. Taking off, landing and other versions (cargo, weapons) haven't been tried. The AN-22 has a
simple cruise mode of its own: leave it off while our autopilot flies, or the two fight over the controls.
FLC climbs at full power, so in the Mirage a short climb runs well past the chosen speed before it settles: use VS for
a few hundred feet.

The Strato and the CL-215 are the planes flown most; the others have had less testing. The autopilot panel shows which
profile is in use next to the NAV button once it's engaged.

Each plane mod has its own controls (throttle, flaps, gear, engine start). The CL-215, for example, spawns with its
engines off and ships no gamepad bindings.

## What a plane without a profile gets

The instruments and the MFD work. What the autopilot can do depends on the plane's controls:

- **Its own controls:** no autopilot. The panel says it doesn't know the plane's controls.
- **The stock `airplaneSurfaces` controls:** the lateral modes (ROL, HDG, NAV). The profile shows as "generic (lateral
  only)".

The vertical modes stay off for these too. Planes disagree on which way "elevator up" goes, and a wrong guess would dive when it
should climb. Pressing ALT, VS or FLC says `vertical modes need a profile for <vehicle>`. SPD needs to know where the
plane keeps its throttle, so it's off too. The autopilot panel shows this as soon as you're in the plane: the buttons
it can't use are dimmed, and a line under them says why.

**To get a plane supported,** [ask in Discussions](https://github.com/dark-swordsman/BeamNG.Flight/discussions/categories/planes)
with the plane mod's name and where to get it.

### Writing a profile yourself

A profile is a Lua file named after the plane's vehicle name (its jbeam folder, e.g. `aerobatic`). It lives at
`lua/ge/extensions/beamngFlight/planes/<vehicle>.lua`. `default.lua` in that folder documents every field, and the
other files there are examples. The important fields are:

- `pitchSign`: which way the plane's pitch input raises the nose (`1` or `-1`). Setting it turns the vertical modes on.
- `rollSign`: which way its roll input rolls right.
- `throttle`: where it keeps its throttle lever, for SPD.
- `controls`: only for planes that don't use `airplaneSurfaces` (see `arrow.lua`, `jgbspitfire.lua`).
- `gains` and `limits`: how hard the autopilot works the controls. Start from a similar plane's.

The game loads files from every mod folder into one file system, so you can try a profile without touching the mod.
Put it under `mods/unpacked/<any folder name>/` at that same path, then restart the game once: the game only looks
for new folders in `mods/unpacked` when it starts. After that, changes to the file take effect when you re-enter the
plane. The autopilot panel shows the profile's `name` next to NAV, so you can tell it was found. If it works, please
send it in, as an issue or a pull request.

## The radar altimeter

The PFD shows the height above the ground (`RA`, lower right of the attitude display) when you're below 2,500 ft.
It needs BeamNG.Earth. Like a real one, it reads the bare terrain, not buildings or trees.

It measures from a point inside the plane, so out of the box it reads a few feet on the ground. **Zero it once per
plane model:**

1. Park on level ground and stop.
2. On the MFD, open **SYS** (SETUP view) and press **ZERO RA**.

From then on it reads 0 on the wheels. The zero is kept per plane model, across restarts. Until it's set, the `RA`
label is amber, SYS shows "not set", and on the ground the PFD shows `ZERO RA: MFD SYS` above it. **CLEAR** forgets it. ZERO RA only works close to the ground and stopped.

The flight timer and departure time (UTIL page) use the radar altitude to tell when you've lifted off, so zeroing it
makes them more accurate.
