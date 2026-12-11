# The autopilot

The autopilot works the way a real light-aircraft or business-jet autopilot does. It flies one **lateral** mode
(where the plane goes) and one **vertical** mode (up and down) at a time, and holds targets called **bugs** that you
set.

## Reading it

- **The PFD's top line** shows the active modes in green: `AP`, then the lateral mode, then the vertical mode. Modes
  that are *armed* (waiting to take over by themselves) show in white below. `AP OFF` means it's off. An armed mode
  flashes for a few seconds when it takes over. `YD` beside `AP` means the yaw damper is on.
- **The autopilot panel** (left of the PFD) has a button for each mode (lit when active) and the bugs. Under its
  buttons, a message line says what just happened, and why when the autopilot refused or disconnected.

## The panel

- **AP** turns it on or off. It turns on in ROL and PIT: wings level, holding the current pitch, and turns the
  [yaw damper](#yd-yaw-damper) on with it.
- **YD**: the yaw damper on its own (see [YD](#yd-yaw-damper)).
- **NAV**: follow the navigator (see [NAV](#nav)).
- One row per bug: **SPD**, **HDG**, **ALT**, **VS**. Each row has:
  - the **mode button**;
  - the **bug's value**: scroll on it to change it (Shift: bigger steps);
  - a **step button**: the left half flips + / −, the right half steps the bug by the value shown, and scrolling on it
    changes the step size;
  - **SYNC**, which sets the bug to the current value.
- **FLC** sits at the end of the SPD row, since it flies the speed bug.

The modes also have keys (see [Controls](controls.md)). Pressing the button of the active mode goes back to ROL / PIT.

## Lateral modes

- **ROL** (the default): wings level.
- **HDG**: turns to the heading bug and holds it.
- <a id="nav"></a>**NAV**: follows the navigator's active leg: a direct-to, or the flight plan's leg (set them up on the
  [MFD](mfd.md)). Near the leg (within one dot on the course deviation indicator), it's active at once. Further off,
  it's **armed** and the current mode keeps flying: set an intercept heading with HDG, and NAV takes over as the plane
  reaches the leg. On a flight plan it turns onto each next leg by itself. With no active leg, NAV says so and does
  nothing.

## Vertical modes

These need a profile for the plane ([Planes](planes.md#what-a-plane-without-a-profile-gets)).

- **PIT** (the default): holds the pitch.
- **ALT**: holds the altitude you were at when you pressed it, **not** the altitude bug.
- **VS**: climbs or descends at the vertical speed bug. Pressing VS sets the bug to your current vertical speed (0 in
  level flight): set it to the rate you want.
- **FLC** (flight level change): climbs or descends toward the altitude bug, holding the speed bug with pitch. You set
  the power, and the power decides how fast it climbs. With SPD on, the throttle goes to full for a climb or idle for a
  descent (the PFD shows `THR CLB` / `THR IDLE`).

**The altitude bug is a target, not a mode.** In PIT, VS and FLC, whenever the bug is set away from your altitude,
**ALTS** shows armed. As the plane nears the bug it levels off by itself and ends in ALT holding the bug.

So, **to change altitude:** set the altitude bug first, then press VS or FLC. Pressing VS or FLC with the bug at your
current altitude just holds it, and the panel tells you to set the bug first.

## YD (yaw damper)

The **yaw damper** works the rudder for you: it damps the side-to-side wobble a swept-wing jet gets (Dutch roll) and
helps keep turns coordinated. As on real planes it's separate from the autopilot:

- **AP** turns on the autopilot and the yaw damper together. Pressing **AP** again turns off only the autopilot; the
  yaw damper stays on.
- **YD** turns on the yaw damper alone, for hand flying. Pressing **YD** while it's on turns off the yaw damper *and*
  the autopilot.
- It stays on when the autopilot disconnects by itself, and turns off when you land or reset the vehicle. When it
  turns off, an amber `YD` flashes on the PFD for a few seconds.
- Your own rudder still works with it on: the yaw damper adds to what you do.

It doesn't trim the rudder: a plane that flies a little sideways with the rudder centred (the Strato does, slightly)
still does. Planes whose profile has no yaw damper show YD dimmed; today that's every plane but the Strato and the
737-100.

## SPD (auto-throttle)

**SPD** holds the speed bug with the throttle. It's separate from the autopilot, as on real planes: it works with the
autopilot off, and an autopilot disconnect leaves it running. If the speed bug was never set, it takes the current
speed.

It turns off when you press SPD again, or by itself when you move the throttle, land, or reset the vehicle. When it
turns off by itself, an amber `SPD OFF` stays on the PFD until you press SPD to acknowledge it.

SPD needs a throttle mapping in the plane's profile. Without one the panel says so.

## Protection and disconnects

- **Low speed protection:** in the vertical modes, the autopilot won't let the speed fall below a limit set in the
  plane's profile. It lowers the nose instead of climbing, and the PFD shows `LOW SPD`. Add power or ask for less climb.
- **It won't engage** below a minimum airspeed set per plane (about 50 kt in the Strato, 80 kt in the CL-215 and the
  Spitfire, 135 kt in the Arrow; the panel tells you), or before the plane's data has arrived.
- **It disconnects** (the panel says why) when:
  - you move the stick firmly;
  - the bank or pitch goes past the profile's limits (60° bank and 30° pitch on most, 50° and 25° in the CL-215);
  - the airspeed gets very low (landed or crashed);
  - you reset the vehicle;
  - the game stops sending it data.
- **"… at its limit: the plane needs more than the profile allows"**: the autopilot has had a control at full
  deflection for a few seconds (a heavy plane, or out of trim). It keeps flying, but may not hold what you asked.
