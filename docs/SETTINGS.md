# Settings

Everything a user should be able to change. Each value lives as a default in one place in the code (named below).
The MFD's SYS page (SETUP, DEBUG) offers some of them, listed in `USER_SETTINGS` (`ui/modules/apps/BeamNGFlight/shared/common.js`):
the user's changes are stored in `/settings/beamngFlight/settings.json` and applied over the defaults. Add to this list
whenever a new value looks like a preference rather than a fact.

## On the SYS page

| setting | default | where |
|---|---|---|
| Display theme (SETUP) | Auto | `SETTINGS.theme` |
| PFD size (SETUP) | 28 | `SETTINGS.pfdHeightVh` |
| MFD size (SETUP) | 40 | `SETTINGS.mfdHeightVh` |
| Repeat flight plan (DEBUG) | off | `SETTINGS.repeatPlan`, read by Lua (`nav.setRepeat`) |
| Radar altimeter zero, per plane model (SETUP, ZERO RA / CLEAR) | not set | `raZero_<model>` in settings.json, read by Lua (`core.lua` raZero) |

## In place (a default in one spot, ready to be overridden)

| setting | default | where |
|---|---|---|
| PFD size (% of screen height) | 28 | `SETTINGS.pfdHeightVh`, `ui/modules/apps/BeamNGFlight/shared/common.js` |
| MFD size (% of screen height, 4:3) | 40 | `SETTINGS.mfdHeightVh`, same file |
| Theme | Auto (Day / Night by the game's lighting) | `SETTINGS.theme` (`"auto"`, `"day"`, `"night"`), same file |
| Map range steps (nm) | 1, 2, 5, 10, 20, 50, 100, 200 | `SETTINGS.mapRangesNm`, same file |
| Map range at start (nm) | 20 | `SETTINGS.mapRangeNm`, same file |
| Map orientation at start | track up (the TRK UP / NORTH UP softkey switches) | `SETTINGS.mapTrackUp`, same file |
| Map: click distance that picks a waypoint / airport (px) | 12 | `SETTINGS.mapPickPx`, same file |
| Map: picked label flash (ms each way) | 750 | `SETTINGS.mapPickFlashMs`, same file |
| Autopilot step buttons per bug | SPD 1 / 10, HDG 1 / 10, ALT 100 / 1000, VS 100 / 500 | `SETTINGS.buttonSteps`, same file |
| Pill scroll wheel steps | SPD 1 / 5, HDG 1 / 5, ALT 10 / 50, VS 10 / 30 | `SETTINGS.wheelLadders`, same file |
| Wheel: gap that steps down (ms) | 250 | `SETTINGS.wheelSlowMs`, same file |
| Wheel: pause that starts over (ms) | 1000 | `SETTINGS.wheelResetMs`, same file |
| Wheel: quick notches that step up | 7 | `SETTINGS.wheelFastRun`, same file |
| Panel message time (ms) | 4000 | `SETTINGS.messageMs`, same file |
| Radar altitude shown below (ft above ground) | 2500 | `SETTINGS.raMaxFt`, same file |
| Nearest airports: how many, how often (s) | 10, 1 | `NEAREST_N`, `NEAREST_EVERY_S`, `lua/ge/extensions/beamngFlight/direct.lua` |
| Airport kinds hidden from the nearest list | heliports (the +HELI button shows them) | `HIDDEN_BY_DEFAULT`, same file |

## Not yet a setting (hard-coded; make it one when the panel comes)

- Custom map styles (`docs/feature-specs/nav-unit.md`).

- Units: knots / km/h / mph, feet / metres, ft/min / m/s (roadmap: later).
- Instrument layout: position and size of each instrument in the full-screen app (`LAYOUT`), show / hide each one
  (roadmap: editable layout).
- Autopilot panel size / scale.
- Autopilot key bindings: already settable in the game's Controls (BeamNG.Flight actions); the panel could link
  there.
- Autopilot disconnect on stick input: threshold (profile `limits.override`, 0.3), or off.
- Autopilot climb / descent rate in ALT (profile `limits.maxVs`), maximum bank in HDG (`limits.bank`): per plane
  today; a user cap on top might make sense.
- UI update rate (`UI_SEND_S` in `lua/ge/extensions/beamngFlight/core.lua`, 30 Hz): lower for slow machines.
