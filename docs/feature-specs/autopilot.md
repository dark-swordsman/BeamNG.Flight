# Milestone 2: basic autopilot

Wing leveler, heading hold, vertical speed and altitude hold, for the Strato HMX-105 and the CL-215. Engaged from a
UI panel and from key bindings; shown on the PFD.

## Modes

- **AP** on / off. Engaging with no mode chosen: **ROL** (wings level) and **PIT** (hold the pitch at engagement).
- Lateral: **ROL** (bank 0) or **HDG** (turn to and hold the heading bug, bank limited per plane).
- Vertical: **PIT**, **VS** (pressing it sets the VS bug to the current vertical speed, then holds the bug), **ALT**
  (fly to and hold the altitude bug as set, climbing or descending at most the plane's `maxVs`; only a bug that was
  never set starts at the current altitude).
- Low speed protection: the vertical modes' pitch is capped at the current pitch plus `gains.speed.kp` degrees per
  m/s of speed above the profile's `protectIas`, the speed predicted `gains.speed.kd` seconds ahead on the current
  trend: short of it the nose goes down until speed recovers, and the trend term keeps it from rocking around
  `protectIas`; far above it the cap never binds (PFD: LOW SPD at the top of the speed tape below `protectIas` + 3 m/s, where the protection may be acting). The
  AP won't engage below `minIas` (e.g. on the runway).
- Pressing HDG, ALT or VS with the AP off engages it in that mode. Pressing an active mode's button goes back to ROL
  / PIT.
- Bugs: heading (°, true), altitude (ft), vertical speed (ft/min). A bug that was never set starts at the current
  value.

## Disconnects (always with a message on screen, in the panel and in the log)

- AP button again (pilot); stick input past the profile's `override` (default 0.3 of full travel) on aileron or
  elevator; bank or pitch beyond the trip limits; IAS below `stopIas` (landed or crashed; low speed in flight is handled by the protection, not a disconnect); the vehicle changes or is replaced; no
  targets from GE for 0.5 s (GE Lua reloaded); no attitude from the probe.

## How it works (docs/ARCHITECTURE.md)

- `lua/ge/extensions/beamngFlight/autopilot.lua` (GE, plane-agnostic): modes, bugs and the outer loops. Each frame
  it turns the flight state into targets: a bank angle (ROL: 0; HDG: `hdgGain` × heading error, limited) and a pitch
  target (PIT) or a vertical speed target (VS; ALT: `altGain` × altitude error, limited to `maxVs`). Sent to the
  vehicle ~30 Hz.
- `lua/vehicle/extensions/beamngFlight/ap.lua` (vehicle VM, the output): inner loops at frame rate on the probe's
  attitude: aileron from bank error (PID with roll rate as D), elevator from pitch error (PID with pitch rate as D);
  a VS target becomes a pitch target (flight path angle for that VS at the current TAS, plus the current AoA, plus a
  correction from the VS error). Commands are limited (`authority`), low-passed (0.15 s: attitude and AoA jitter
  made the CL-215's elevator buzz) and rate limited (`rate`), then **added** to
  `electrics.aileron / elevator` in the extensions' `updateGFX` hook: after `airplaneSurfaces` wrote stick + trim
  there, before `hydros` read it (lua/vehicle/main.lua order). The pilot's input stays in; trim is untouched. No
  rudder yet.
- `lua/ge/extensions/beamngFlight/planes/<jbeam model>.lua`: per-plane profile: `rollSign`, `pitchSign` (the sign
  that makes the nose go up: Strato −1, CL-215 +1), gains, limits. No profile: lateral modes only ("no profile for
  <model>").
- Keys: `lua/ge/extensions/core/input/actions/beamngFlight.json` and `settings/inputmaps/keyboard_beamngFlight.json`.

## UI

- PFD: a mode line at the top in fixed columns (AP, lateral, vertical mode, green when active), heading bug
  on the heading tape, altitude bug on the altitude tape (with its value above), VS bug on the VSI in VS mode.
- Autopilot panel (in the full-screen "BeamNG.Flight" app, left of the PFD): AP / HDG / ALT / VS buttons, each bug in a pill (scroll wheel, accelerating: HDG 1 / 5, ALT 10 / 50,
  VS 10 / 30; 7 quick notches climb a step, a 250 ms gap drops one, 1 s starts over; Shift: the biggest),
  a +/− toggle for its step buttons (HDG 1 / 10, ALT 100 / 1000, VS 100 / 500), SYNC (bug to current), the plane
  profile in use and the last disconnect reason.

## Default keys

| key | action |
|---|---|
| Alt+1 | AP on / off |
| Alt+2 / Alt+3 / Alt+4 | HDG / ALT / VS |
| Alt+H / Alt+J | heading bug −5° / +5° |
| Alt+PgDn / Alt+PgUp | altitude bug −100 / +100 ft |
| Alt+End / Alt+Home | VS bug −100 / +100 ft/min |

## Tuning

Gains start as guesses and get tuned in game. While engaged the vehicle logs a trace line twice a second (`ap:`
bank / pitch / VS target vs actual, commands) so tuning can be read from `beamng.log`. Edit the profile, reload
`beamngFlight_core` in Mod Dev Tools (that also unloads the vehicle side, so `ap.lua` changes load too), engage
again (the profile is sent on engagement).

## Done when (in-game test, Strato first, then CL-215)

Passed 2026-12-04 on both planes; milestone 2 closed. Gains as tuned live in `planes/aerobatic.lua` and
`planes/cl215.lua`.

- Strato HMX-105: tests 1-5 with its starting gains; retested after the ALT, low speed protection, panel and command
  low-pass changes: pitch held within ~0.2°, ALT climbs at `maxVs`, low speed protection holds 61-63 kt (just above
  `protectIas`, 58 kt) at idle in a glide.
- CL-215: starting gains, then pitch integrator 0.3 → 0.5 and `gains.speed.kd` 2.5. Wings within ~0.5°, HDG turns
  overshoot the 20° bank by ~4° then settle, VS within ~0.3 m/s. The command low-pass (0.15 s) stopped an elevator
  buzz. Low speed protection holds 85-92 kt (`protectIas` 87 kt); at idle it glides (~13:1).
- Known limits, both planes: untrimmed, the AP holds all the elevator through the pitch integrator, which saturates
  at low speed and leaves a slow pitch / VS cycle (CL-215 about ±2°, 15-20 s): auto-trim, #25. A long climb at
  `maxVs` bleeds speed (CL-215 117 → 91 kt) for lack of power: auto-throttle, #5.

1. AP on in level cruise: wings level, pitch held, no oscillation; a bank of 20° rolled in by hand is taken out
   after releasing the stick.
2. HDG: a 90° heading change turns at the profile's bank and rolls out within ~3° without overshooting much.
3. VS +500 / −500 ft/min holds within ~100 ft/min.
4. ALT holds within ~50 ft; a bug change of 1000 ft climbs at about `maxVs` and levels off without overshooting much.
5. Every disconnect cause gives its message; stick input takes over immediately.

## Resume after a reload (2026-12-04)

A reload of our GE code (Mod Dev Tools, `dev/remote.py reload`, Ctrl+L) used to drop the autopilot. Now it saves its
state (engaged, modes, bugs, vehicle id) to `<user folder>/settings/beamngFlight/apresume.json` every 2 s and on
unload; after a reload, a snapshot under 60 s old for the same vehicle restores the bugs and, if it was engaged,
engages again in the same modes once the plane's data is back (gives up after 20 s). Switching it off, or the
vehicle cutting it, saves at once, so it doesn't come back. The plane flies hands-off for the second or so between.
