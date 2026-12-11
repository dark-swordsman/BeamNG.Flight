# Getting started

## What you need

- **BeamNG.drive.**
- **A plane mod.** Any plane mod that uses the game's `airplaneSurfaces` controller gets the instruments. The ones
  flown most with this mod are the Strato HMX 920 and the Canadair CL-215. See [Planes](planes.md).
- **[BeamNG.Earth](https://github.com/TecnaGamer/BeamNG.Earth)** (recommended). The mod is built for flying over its
  real-world terrain. Airports, the moving map, navigation, the radar altimeter and airport lights all need it. On
  other maps you get the instruments and the autopilot, but positions don't match real places (see
  [Troubleshooting](troubleshooting.md#not-on-beamngearth)).

The mod has only been tested on Linux so far. It isn't meant to be Linux-only, but nobody has tried it on Windows
yet: if you do, reports are welcome on the project's GitHub page.

## Install

Install it from BeamNG.Earth's Add-ons page (**Add from GitHub**, `dark-swordsman/BeamNG.Flight`), or download
`beamng-flight.zip` from the [latest release](https://github.com/dark-swordsman/BeamNG.Flight/releases/latest) and put
it in your BeamNG user folder's `mods/` folder (the one next to `settings/`). Don't unpack the zip.

The companion program (dev builds, optional: real weather for the radio's ATIS) is a separate file,
`beamng-flight-companion.py`, that BeamNG.Earth can't install with the mod yet. The steps to add it by hand are at the
top of each release's notes; what it sends is in [data and network](data.md).

## Put the instruments on screen

The mod is one UI app. **With BeamNG.Earth** it's set up for you: the first time the mod runs, it makes a UI layout
called **BeamNG.Flight** for flying and switches to it. It has the instruments, the game's messages and input hints,
and BeamNG.Earth's credits, connection and status bar: none of the car apps (speedometer, drag race, powertrain).

Then the **Getting Started** panel comes up in the middle of the screen with the basics. It comes up at every start
until you tick **Don't show this again**; the settings (below) and the HELP page open it again. Its **SWITCH BACK**
puts back the layout BeamNG.Earth used before (for a player who had BeamNG.Flight's layout already, BeamNG.Earth's
own). The instruments leave the screen with it; to get them back, open the game's menu → **UI Apps** and under
**HUD Layouts** press **Use** on BeamNG.Flight.

### The settings and UI layouts

The small plane icon left of the autopilot panel opens a bar; its **SETTINGS** opens BeamNG.Flight's settings, in
three tabs:

- **GENERAL**: open the Getting Started panel, and whether it shows at each start.
- **INSTRUMENTS**: show or minimize each instrument, **EDIT LAYOUT** and **RESET** (see
  [Moving the instruments](#moving-the-instruments)).
- **UI LAYOUTS**: the layouts for BeamNG.Earth (Getting Started's **CHOOSE A LAYOUT…** opens it too).

On **UI LAYOUTS**:

- **USE**: which of the layouts with the instruments BeamNG.Earth uses.
- **MAKE FRESH LAYOUT**: another layout like the first one, with the BeamNG.Earth apps you tick.
- **COPY**: a copy of any layout you have, with the instruments added. Its car apps come along: remove them in the
  UI apps editor.

Each makes a new layout (BeamNG.Flight 2, 3, ...): a layout you have is never changed. You can also switch layouts in
the UI apps editor's layout menu; the mod won't switch back. Deleting every BeamNG.Flight layout makes the mod set
one up again next time.

**Without BeamNG.Earth**, or to add it to another layout, add it once by hand:

1. In the game, open the UI apps editor (the menu's **UI Apps**, then **Edit apps**).
2. Click **Add app** and pick **BeamNG.Flight**.
3. Save.

The size and position of the app's box in the editor don't matter: the app covers the whole screen and places its
instruments itself. Only the instruments take mouse clicks; everything else goes through to the game.

What you should see:

- **PFD** (primary flight display), bottom middle: attitude, speed, altitude, vertical speed, heading.
- **Autopilot panel**, left of the PFD.
- **MFD** (multi-function display), top right: moving map and the other pages.

Press **Alt+0** to hide or show all three (for screenshots, say). The game's own **Alt+U** hides the whole UI.

The PFD says "Waiting for beamngFlight_core…" until the mod's game-side code is running.

### Moving the instruments

The small plane icon left of the autopilot panel is BeamNG.Flight's own. Click it to open a bar beside it:

- **PFD**, **AP**, **MFD**: one tab per instrument. A lit tab is shown; click it to minimize that instrument and
  again to bring it back. The MFD can also fold to its top two bars (pages and data) with the **–** at the right end of its page bar; **+** or
  a page tab unfolds it.
- **SETTINGS**: BeamNG.Flight's settings ([above](#the-settings-and-ui-layouts)).
- **EDIT LAYOUT**: move and resize everything. Drag an instrument to move it, drag a corner to resize it (it keeps its
  shape). Edges snap to the screen's edges and centre lines and to the other instruments; hold **Shift** to place
  freely. The icon can be moved too. **RESET** (press twice) puts everything back; **DONE** ends it.

Some other UI apps take every click inside their box, even where it's empty. In edit mode, those that sit above
BeamNG.Flight show as orange hatched zones with the app's name, and an instrument placed under one says so on its
label: once you press DONE, that app gets the clicks there. Move the instrument, or move or remove the other app in the
game's UI apps editor.

Edit mode also opens with **Alt+9**, or **EDIT LAYOUT** in the settings' INSTRUMENTS tab. The layout is kept
across restarts. Sizes and places are in proportion to the screen's height, so on another screen the instruments keep
their corners and sizes.

## First flight

1. Spawn a plane on a runway (on BeamNG.Earth, near an airport).
2. **Zero the radar altimeter**, once per plane model: parked on level ground, open the MFD's **SYS** page and press
   **ZERO RA**. Until you do, the radar altitude's "RA" label on the PFD is amber and it doesn't read 0 on the
   wheels. See [Planes](planes.md#the-radar-altimeter).
3. Take off and climb away by hand.
4. Engage the autopilot with **Alt+1** or the panel's **AP** button. It holds the wings level and the current pitch.
5. Set the heading bug (Alt+H / Alt+J, or scroll on the HDG row) and press **HDG** (Alt+2) to turn to it.
6. Set the altitude bug (Alt+Page Up / Page Down), then climb or descend to it with either mode; both level off at
   the bug by themselves.
   - **FLC** (Alt+5): holds the speed bug; set the power to climb or descend.
   - **VS** (Alt+4), then set the vertical speed bug to the rate you want (Alt+Home / Alt+End, or scroll on the VS
     row), e.g. +1000 ft/min.
7. To fly to an airport: on the MFD's **NRST** page, double-click an airport (direct-to), then press **NAV** on the
   autopilot panel.

Any firm stick input disconnects the autopilot, as in a real plane.

Some planes only get part of the autopilot: without a profile for the plane, steps 4 to 6 give you the heading modes
but not the altitude ones. See [Planes](planes.md#what-a-plane-without-a-profile-gets).

Next: [Controls](controls.md), [the MFD](mfd.md), [the autopilot](autopilot.md).
