// Shared by the BeamNG.Flight app's components: user settings, units, number formatting, calls into GE Lua.
import { useBridge } from "@/bridge"

export const BUILD = "flight 14"

// Values a user should be able to change (a settings panel will override these; docs/SETTINGS.md lists them all)
export const SETTINGS = {
  pfdHeightVh: 28,                 // PFD height, % of the screen's height (bottom middle)
  mfdHeightVh: 46,                 // MFD height, % of the screen's height (top right); 4:3
  theme: "auto",                   // "auto" (day / night by the game's time of day), "day" or "night"
  buttonSteps: { hdg: [1, 10], alt: [100, 1000], vs: [100, 500] },   // the AP panel's step buttons
  wheelLadders: { hdg: [1, 5], alt: [10, 50], vs: [10, 30] },        // pill scroll wheel steps, smallest first
  wheelSlowMs: 250,                // a notch this long after the last: one step down
  wheelResetMs: 1000,              // this long: back to the smallest step
  wheelFastRun: 7,                 // this many quick notches in a row: one step up
  messageMs: 4000,                 // how long a panel message (e.g. "no airport XYZ") stays up
}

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

// Calls into beamngFlight_core (lua/ge/extensions/beamngFlight/core.lua); does nothing while it isn't loaded
function core(fn, args) {
  useBridge().api.engineLua("if beamngFlight_core then beamngFlight_core." + fn + "(" + args.join(", ") + ") end")
}
// the autopilot: beamngFlight_core.ap(cmd, number) (lua/ge/extensions/beamngFlight/autopilot.lua)
export function ap(cmd, arg) { core("ap", [JSON.stringify(cmd)].concat(arg !== undefined ? [String(Number(arg))] : [])) }
// airports and direct-to: beamngFlight_core.airport(cmd, arg) (lua/ge/extensions/beamngFlight/direct.lua); 'info'
// answers with the 'BeamNGFlightAirportInfo' event
export function airport(cmd, arg) { core("airport", [JSON.stringify(cmd)].concat(arg !== undefined ? [JSON.stringify(arg)] : [])) }
// the app tells Lua it's open (true) or closed (false)
export function hello(on) { core("hello", [String(on)]) }
