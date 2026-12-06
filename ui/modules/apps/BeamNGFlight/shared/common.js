// Shared by the BeamNG.Flight app's components: user settings, units, number formatting, calls into GE Lua.
import { reactive } from "vue"
import { useBridge } from "@/bridge"

export const BUILD = "flight 21"

// Values a user should be able to change (docs/SETTINGS.md lists them all). Reactive: the SYS page's choices
// (USER_SETTINGS, stored by Lua) are applied over these defaults.
export const SETTINGS = reactive({
  pfdHeightVh: 28,                 // PFD height, % of the screen's height (bottom middle)
  mfdHeightVh: 40,                 // MFD height, % of the screen's height (top right); 4:3
  theme: "auto",                   // "auto" (day / night by the game's time of day), "day" or "night"
  mapRangesNm: [1, 2, 5, 10, 20, 50, 100, 200],   // the map's range steps (plane to the nearer edge)
  mapRangeNm: 20,                  // the map's range at start, one of mapRangesNm
  mapTrackUp: true,                // the map at start: track up (true) or north up
  mapPickPx: 12,                   // a map click this close to a waypoint or airport picks it (else a lat / lon)
  mapPickFlashMs: 750,             // the picked item's label flashes, this long each way
  mapBase: "off",                  // the map's base map at start: "off", "map" (topographic) or "sat" (satellite)
  mapTerrain: false,               // the map's terrain shading at start (red / yellow relative to the plane)
  mapTrackVectorS: 60,             // the track vector's look-ahead at start, s (0: off)
  mapTrackVectorSteps: [0, 30, 60, 120, 300, 600, 1200],   // its choices, s (as real units: 30 s to 20 min)
  buttonSteps: { spd: [1, 10], hdg: [1, 10], alt: [100, 1000], vs: [100, 500] },   // the AP panel's step sizes (button and pill wheel; scroll on the button to pick), first = default
  messageMs: 4000,                 // how long a panel message (e.g. "no airport XYZ") stays up
  raMaxFt: 2500,                   // the PFD shows the radar altitude below this height above ground
  repeatPlan: false,               // debug: past the last waypoint the plan starts over (nav.lua; real units don't)
})
const DEFAULTS = { ...SETTINGS }

// What the SYS page offers, in its order: SETUP (as a real unit's setup page) and DEBUG (ours only). Each takes one
// of `values` (shown through `text`); the knob / arrows step through them.
const range = (a, b, step) => Array.from({ length: Math.floor((b - a) / step) + 1 }, (_, i) => a + i * step)
export const USER_SETTINGS = {
  SETUP: [
    { key: "theme", label: "Display theme", values: ["auto", "day", "night"],
      text: v => ({ auto: "AUTO (time of day)", day: "DAY", night: "NIGHT" })[v] },
    { key: "pfdHeightVh", label: "PFD size", values: range(16, 50, 2), text: v => v + "% of screen height" },
    { key: "mfdHeightVh", label: "MFD size", values: range(24, 70, 2), text: v => v + "% of screen height" },
  ],
  DEBUG: [
    { key: "repeatPlan", label: "Repeat flight plan", values: [false, true], text: v => v ? "ON" : "OFF",
      note: "Past the last waypoint the plan starts over (A B C D A flies the square again). Real units stop at the end." },
  ],
}

// the versions Lua reports (core.lua versions()), for the SYS page's STATUS
export const SYS = reactive({ versions: {} })

// Lua's 'BeamNGFlightSettings' message: apply what the user changed over the defaults (unknown keys and values that
// aren't on offer are ignored: an old file never breaks the panel)
export function applySettings(msg) {
  const vals = (msg && msg.values) || {}
  for (const list of Object.values(USER_SETTINGS)) {
    for (const s of list) {
      const v = vals[s.key]
      SETTINGS[s.key] = s.values.includes(v) ? v : DEFAULTS[s.key]
    }
  }
  if (msg && msg.versions) SYS.versions = msg.versions
}
export function isDefault(key) { return SETTINGS[key] === DEFAULTS[key] }

// SI (what Lua sends) to the units shown
export const KT = 1.943844, FT = 3.280840, FPM = 196.850394

export function num(x) { return typeof x === "number" && isFinite(x) }
// Lua sends an empty table as {}, not []
export function arr(x) { return !x ? [] : Array.isArray(x) ? x : Object.values(x) }
export function wrap360(d) { return ((d % 360) + 360) % 360 }
export function pad3(d) { return String(Math.round(wrap360(d)) % 360).padStart(3, "0") }
export function nm(m) { return num(m) ? (m / 1852 < 100 ? (m / 1852).toFixed(1) : String(Math.round(m / 1852))) : "---" }
export function eta(s) {
  if (!num(s)) return "--:--"
  const m = Math.round(s / 60)
  return m >= 60 ? Math.floor(m / 60) + "h" + String(m % 60).padStart(2, "0") : m + " min"
}
export function brgText(b) { return num(b) ? pad3(b) + "°" : "---" }

// Wheel notches from wheel events, down / towards you positive. A mouse notch is one event with a big delta, whose
// size depends on the system (100 or 120 px, 3 lines): counting 100 px as a notch made a 120 px mouse take an extra
// step every 5 notches. So a big event counts as one notch (or a few, for a coalesced fast spin, in 120s); small ones
// (a touchpad) add up to 100 px a notch. One stepper per thing scrolled.
export function wheelStepper() {
  let sum = 0
  return function (e) {
    const d = e.deltaY || e.deltaX   // (Shift+wheel scrolls sideways in Chromium)
    const px = e.deltaMode === 1 ? d * 40 : e.deltaMode === 2 ? d * 800 : d
    if (Math.abs(px) >= 50) { sum = 0; return Math.sign(px) * Math.max(1, Math.round(Math.abs(px) / 120)) }
    sum += px
    const n = Math.trunc(sum / 100)
    sum -= n * 100
    return n
  }
}

// Great circle on a sphere, as lua/ge/extensions/beamngFlight/geo.lua: metres, degrees true
const R = 6371008.8, RAD = Math.PI / 180
export function distance(lat1, lon1, lat2, lon2) {
  const dp = (lat2 - lat1) * RAD, dl = (lon2 - lon1) * RAD
  const a = Math.sin(dp / 2) ** 2 + Math.cos(lat1 * RAD) * Math.cos(lat2 * RAD) * Math.sin(dl / 2) ** 2
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(a)))
}
export function bearing(lat1, lon1, lat2, lon2) {
  const p1 = lat1 * RAD, p2 = lat2 * RAD, dl = (lon2 - lon1) * RAD
  return wrap360(Math.atan2(Math.sin(dl) * Math.cos(p2), Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dl)) / RAD)
}
// the point d metres from lat / lon along the true bearing brg
export function destination(lat, lon, d, brg) {
  const p1 = lat * RAD, l1 = lon * RAD, t = brg * RAD, a = d / R
  const p2 = Math.asin(Math.sin(p1) * Math.cos(a) + Math.cos(p1) * Math.sin(a) * Math.cos(t))
  const l2 = l1 + Math.atan2(Math.sin(t) * Math.sin(a) * Math.cos(p1), Math.cos(a) - Math.sin(p1) * Math.sin(p2))
  return [p2 / RAD, ((l2 / RAD + 540) % 360) - 180]
}
// "39.5712N 104.8523W"
export function latLonText(lat, lon) {
  return Math.abs(lat).toFixed(4) + (lat < 0 ? "S" : "N") + " " + Math.abs(lon).toFixed(4) + (lon < 0 ? "W" : "E")
}

// Calls into beamngFlight_core (lua/ge/extensions/beamngFlight/core.lua); does nothing while it isn't loaded
function core(fn, args) {
  useBridge().api.engineLua("if beamngFlight_core then beamngFlight_core." + fn + "(" + args.join(", ") + ") end")
}
// the autopilot: beamngFlight_core.ap(cmd, number) (lua/ge/extensions/beamngFlight/autopilot.lua)
export function ap(cmd, arg) { core("ap", [JSON.stringify(cmd)].concat(arg !== undefined ? [String(Number(arg))] : [])) }
// airports and direct-to: beamngFlight_core.airport(cmd, arg) (lua/ge/extensions/beamngFlight/direct.lua); 'info'
// answers with the 'BeamNGFlightAirportInfo' event
export function airport(cmd, arg) { core("airport", [JSON.stringify(cmd)].concat(arg !== undefined ? [JSON.stringify(arg)] : [])) }
// the flight plan: beamngFlight_core.fpl(cmd, a, b) (lua/ge/extensions/beamngFlight/nav.lua); the plan comes back as
// the 'BeamNGFlightPlan' event
export function fpl(cmd, a, b) {
  core("fpl", [JSON.stringify(cmd)].concat([a, b].filter(x => x !== undefined && x !== null).map(x => JSON.stringify(x))))
}
// the map: the airports and runways within radius m of lat / lon, answered with the 'BeamNGFlightMap' event
export function mapView(lat, lon, radius) { core("map", [lat, lon, radius].map(x => String(Number(x)))) }
// the map's terrain layer: ground elevations round lat / lon within radius m, answered with 'BeamNGFlightTerrain'
export function terrain(lat, lon, radius) { core("terrain", [lat, lon, radius].map(x => String(Number(x)))) }
// settings: 'get', or 'set' key value (the default: value null); answered with 'BeamNGFlightSettings'. A set shows at
// once, before Lua's answer.
export function setting(cmd, key, value) {
  if (cmd === "set") SETTINGS[key] = value === null ? DEFAULTS[key] : value
  core("settings", [JSON.stringify(cmd)].concat(key !== undefined ? [JSON.stringify(key), value === null || value === DEFAULTS[key] ? "nil" : JSON.stringify(value)] : []))
}
// the radar altimeter's zero for this plane: 'set' (parked: the current height becomes 0) or 'clear'
export function raZero(cmd) { core("raZero", [JSON.stringify(cmd)]) }
// the app tells Lua it's open (true) or closed (false)
export function hello(on) { core("hello", [String(on)]) }
