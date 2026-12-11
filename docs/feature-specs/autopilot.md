# Milestone 2: basic autopilot

Wing leveler, heading hold, vertical speed and altitude hold, for the Strato HMX 920 and the CL-215. Engaged from a
UI panel and from key bindings; shown on the PFD.

## Modes

- **AP** on / off. Engaging with no mode chosen: **ROL** (wings level) and **PIT** (hold the pitch at engagement).
- Lateral: **ROL** (bank 0), **HDG** (turn to and hold the heading bug, bank limited per plane) or **NAV** (follow the
  navigator's active leg, docs/feature-specs/navigation.md).
- Vertical: **PIT**, **ALT**, **VS**, **FLC**, and **ALTS** (the level-off), below.
- Modes can be **armed** (white on the PFD): waiting to take over by themselves. **Active** modes are green. When an
  armed mode takes over it moves into the active column and flashes for 10 s.
- **YD**, the yaw damper (#4, 2026-12-10), a separate function like SPD. Below.

## Yaw damper (YD, #4, 2026-12-10)

Follows real units (`docs/references/autopilot.md`, "Yaw damper and turn coordination", and the G1000 guide's
pp. 439-441 on engaging it).

- **Engaging:** AP engages the autopilot and the yaw damper together; YD engages the yaw damper alone. AP pressed
  again turns off the autopilot only; YD pressed while on turns off both. The autopilot disconnecting by itself (the
  pilot's stick, attitude limits) leaves the yaw damper on.
- **Turns off by itself:** IAS below `stopIas` (landed), a vehicle reset, no keep-alive from GE for 0.5 s. The pilot's
  rudder doesn't disconnect it; their input stays in, ours is added on top.
- **PFD:** green `YD` beside `AP` in the AP column (alone there when the AP is off); an amber `YD` flashing for 5 s
  after it turns off.
- **How it flies** (vehicle side, `ap.lua`): rudder = scale × (`ks` × sideslip − `kr` × washed-out yaw rate), limited
  to `yawAuthority`, low-passed and rate limited like the other commands. The washout (a high-pass, `washout` s) lets
  a steady turn's yaw rate through so the damper doesn't fight turns. scale = min(1, (`yawRefIas` / IAS)²), as the
  A300-600's yaw damper gain. The yaw rate is the probe's, the forward vector's swing toward the right wing.
- **Per plane:** `yawSign` (nil: no YD, button dimmed), `controls.yaw` (default `rudder`), `yawRefIas`, `gains.yaw`.
  Tuned on the 737-100 by a rudder kick (dev/testplans/737-yaw.json): `kr` 0.1, `ks` 0 halved the Dutch roll's
  settling time (19 s to 8.6 s); `ks` 0.05 made it worse (26 s), and `kr` 0.2 too (12 s). The Strato: `kr` 0.05,
  `ks` 0.05; its steady trim slip (0.8°) stays, since a yaw damper doesn't trim (#132).
- **Not done:** rudder trim (#132); engine-failure yaw compensation (real units do it in takeoff / go-around only).

## Modes in detail (#40, #42, 2026-12-06)

Follows real units (`docs/references/autopilot.md`); deliberate differences are marked.

- **NAV** pressed within one CDI dot of the leg (half the CDI's full scale: 1 nm en route, 0.5 nm terminal):
  active at once. Further off: **armed**, while HDG or ROL keeps flying (set an intercept heading with HDG). Armed NAV
  becomes active when the plane is closing on the leg and within the turn's lead: R·(1 − cos Δ) + 100 m, with
  R = gs² / (g·tan bank) at the profile's bank limit and Δ the angle between the ground track and the leg (ours: real
  units don't document this). Parallel or flying away: stays armed. NAV pressed again (armed or active): off. HDG
  cancels an active NAV; an armed NAV stays armed under HDG (that's the intercept). No active leg: NAV is refused;
  losing the leg disarms it or drops to ROL, with a message.
- The **altitude preselect** (the ALT bug) is a target, not a mode. To change altitude: set the preselect, then VS or
  FLC.
- **ALT** holds the altitude when pressed (rounded to 10 ft), whatever the preselect says; a climb in progress is
  stopped and brought back. Changing the preselect in ALT doesn't move it.
- **VS** takes the current vertical speed (rounded to 100 ft/min) and holds the VS bug.
- **FLC** (flight level change) climbs or descends toward the preselect holding the SPD bug with pitch: with SPD on
  it keeps the bug as set (as airliners: the selected speed), with SPD off pressing it sets the bug to the current
  IAS (as GA units without an auto-throttle). Nose up slows the plane, nose down speeds it up; how fast it climbs depends on
  the power. It never climbs away from the preselect (in a climb the nose stays above level flight, in a descent
  below). With SPD on, the auto-throttle goes to full power climbing and idle descending (THR on the mode line) and
  back to holding the SPD bug when ALTS captures (as airliners' auto-throttles; a GA unit without one leaves the
  power to the pilot: a per-aircraft choice for later, #51). Low speed protection still caps the pitch.
- **ALTS** is armed in PIT, VS and FLC whenever a preselect is set more than 50 ft away. It becomes active (green
  ALTS, ALT armed) when closing on the preselect and the level-off rate is no more than the current vertical speed,
  so it starts from the current rate and only shrinks; at 50 ft it becomes ALT holding the preselect. The level-off
  rate: `altGain` × distance near the preselect, and further out a curve that slows the plane at 0.1 g (ours: real
  units don't document theirs), not capped at `maxVs` so a fast FLC descent levels off smoothly. Changing the
  preselect while ALTS is active goes back to PIT with ALTS armed for the new value.
- Pressing VS or FLC with the preselect within 50 ft of the current altitude captures it at once (ALT), with a
  message to set the preselect first (real units do the same, without the message). FLC with no preselect at all:
  refused.
- Pressing the button of the active vertical mode goes back to PIT; of the active lateral mode, to ROL.
- **Behaviour change** from milestone 2: ALT no longer climbs to the bug.
- **SPD** (the auto-throttle, #46) is a separate function, as on real aircraft: it holds the SPD bug with the
  throttle with the autopilot on or off, and an autopilot disconnect (button, stick, trip limits) leaves it running.
  It turns off with SPD again (an amber **SPD OFF** shows 5 s), or by itself: the pilot moving the throttle, airspeed
  below `stopIas`, a vehicle reset, no speed from GE. Then **SPD OFF** stays amber on the PFD until SPD is pressed to
  acknowledge it (the next press turns SPD on again). Engaging needs the profile's throttle mapping and `minIas`. In
  FLC with the AP it drives the throttle to full / idle (THR); with the AP off there's no FLC, so it holds the bug.
  The lever stays where SPD left it when it turns off (no thrust jump).
- Low speed protection: the vertical modes' pitch is capped at the current pitch plus `gains.speed.kp` degrees per
  m/s of speed above the profile's `protectIas`, the speed predicted `gains.speed.kd` seconds ahead on the current
  trend: short of it the nose goes down until speed recovers, and the trend term keeps it from rocking around
  `protectIas`; far above it the cap never binds (PFD: LOW SPD at the top of the speed tape below `protectIas` + 3 m/s, where the protection may be acting). The
  AP won't engage below `minIas` (e.g. on the runway).
- Pressing HDG, NAV, ALT, VS or FLC with the AP off engages it in that mode. Pressing an active mode's button goes
  back to ROL / PIT.
- Bugs: heading (°, true), altitude (ft), vertical speed (ft/min). A bug that was never set starts at the current
  value.

## Disconnects (always with a message on screen, in the panel and in the log)

- AP button again (pilot); stick input past the profile's `override` (default 0.3 of full travel) on aileron or
  elevator; bank or pitch beyond the trip limits; IAS below `stopIas` (landed or crashed; low speed in flight is handled by the protection, not a disconnect); the vehicle changes or is replaced; no
  targets from GE for 0.5 s (GE Lua reloaded); no attitude from the probe.

## How it works (docs/ARCHITECTURE.md)

- `lua/ge/extensions/beamngFlight/autopilot.lua` (GE, plane-agnostic): modes, bugs and the outer loops. Each frame
  it turns the flight state into targets: a bank angle (ROL: 0; HDG: the bank that turns at heading error / `hdgTau` at the true airspeed, limited; docs/references/autopilot.md "Heading capture") and a pitch
  target (PIT), a vertical speed target (VS; ALT / ALTS: `altGain` × altitude error, limited to `maxVs`) or an
  airspeed target (FLC, with the direction to the preselect and, with SPD, THR full / idle). Sent to the vehicle
  ~30 Hz. Arming and capturing (NAV, ALTS) happen here too.
- FLC on the vehicle side: the pitch target is the current pitch plus `gains.flc.kp` degrees per m/s of IAS above
  the target, plus `gains.flc.kd` seconds of the IAS trend (defaults in ap.lua), held at or above level flight in a
  climb and at or below in a descent.
- `lua/vehicle/extensions/beamngFlight/ap.lua` (vehicle VM, the output): inner loops at frame rate on the probe's
  attitude: aileron from bank error (PID with roll rate as D), elevator from pitch error (PID with pitch rate as D);
  a VS target becomes a pitch target (flight path angle for that VS at the current TAS, plus the current AoA, plus a
  correction from the VS error). Commands are limited (`authority`), low-passed (0.15 s: attitude and AoA jitter
  made the CL-215's elevator buzz) and rate limited (`rate`), then **added** to
  `electrics.aileron / elevator` in the extensions' `updateGFX` hook: after `airplaneSurfaces` wrote stick + trim
  there, before `hydros` read it (lua/vehicle/main.lua order). The pilot's input stays in; trim is untouched. The
  rudder is the yaw damper's (above).
- `lua/ge/extensions/beamngFlight/planes/<jbeam model>.lua`: per-plane profile: `rollSign`, `pitchSign` (the sign
  that makes the nose go up: Strato −1, CL-215 +1), gains, limits. No profile: lateral modes only ("no profile for
  <model>").
- Keys: `lua/ge/extensions/core/input/actions/beamngFlight.json` and `settings/inputmaps/keyboard_beamngFlight.json`.

## UI

- PFD: a mode line at the top in fixed columns (AP and YD, lateral, vertical mode, green when active; armed modes in a
  smaller white row under their column; SPD / THR / SPD OFF on the right, also with the AP off), heading bug on the heading tape, altitude bug on
  the altitude tape (with its value above), VS bug on the VSI in VS mode. Vertical column: ALT 6200 / ALTS 8000 /
  VS +500 / FLC 120 / PIT.
- Autopilot panel (in the full-screen "BeamNG.Flight" app, left of the PFD): AP / YD / NAV / HDG / ALT / VS buttons, FLC
  at the end of the SPD row (a button lights when its mode is active, outlined when armed), each bug in a pill (scroll wheel: steps by the step button's size, Shift: the biggest), a step button split in two (left half: + / −; right half: step the bug; scroll on it for the size: SPD / HDG 1 / 10, ALT 100 / 1000 like a real unit's altitude knob, VS 100 / 500), SYNC (bug to current), the plane
  profile in use and the last disconnect reason.

## Default keys

| key | action |
|---|---|
| Alt+1 | AP on / off |
| Alt+2 / Alt+3 / Alt+4 / Alt+5 | HDG / ALT / VS / FLC |
| Alt+H / Alt+J | heading bug −5° / +5° |
| Alt+PgDn / Alt+PgUp | altitude bug −100 / +100 ft |
| Alt+End / Alt+Home | VS bug −100 / +100 ft/min |

## Tuning

Gains start as guesses and get tuned in game. While engaged the vehicle logs an `ap:` line (bank / pitch / VS
target vs actual, commands) every 30 s with the largest errors and commands since the last one; Mod Dev Tools'
"Autopilot trace" switch makes it twice a second, so tuning can be read from `beamng.log`. Edit the profile, reload
`beamngFlight_core` in Mod Dev Tools (that also unloads the vehicle side, so `ap.lua` changes load too), engage
again (the profile is sent on engagement).

## Done when (in-game test, Strato first, then CL-215)

Passed 2026-12-04 on both planes; milestone 2 closed. Gains as tuned live in `planes/aerobatic.lua` and
`planes/cl215.lua`.

- Strato HMX 920: tests 1-5 with its starting gains; retested after the ALT, low speed protection, panel and command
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
state (engaged, modes, armed modes, bugs, ALT's held altitude, vehicle id) to `<user folder>/settings/beamngFlight/apresume.json` every 2 s and on
unload; after a reload, a snapshot under 60 s old for the same vehicle restores the bugs and, if it was engaged,
engages again in the same modes once the plane's data is back (gives up after 20 s). Switching it off, or the
vehicle cutting it, saves at once, so it doesn't come back. The plane flies hands-off for the second or so between.
