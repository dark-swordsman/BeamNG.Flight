// Shared by the BeamNG.Flight app's components: user settings, units, number formatting, calls into GE Lua.
import { reactive } from "vue"
import { useBridge } from "@/bridge"

export const BUILD = "flight 23"

// Values a user should be able to change (docs/SETTINGS.md lists them all). Reactive: the SYS page's choices
// (USER_SETTINGS, stored by Lua) are applied over these defaults.
export const SETTINGS = reactive({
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
  infiniteFuel: false,             // debug: the player vehicle's fuel and batteries held where they are (fuel.lua)
  radioOff: false,                 // debug: the radios off, no reception, sound or speech (radio.lua setOff)
  cabinFilter: "plane",            // debug: the cabin sound filter, "plane" (its own) or 0..1 (cabin.lua)
  dataField1: "GS",                // the MFD data bar's four fields (DATA_FIELDS), left to right; real units' defaults
  dataField2: "DTK",
  dataField3: "TRK",
  dataField4: "ETE",
  timeFormat: "lcl24",             // the clock: "utc", "lcl24" (local, 24 h) or "lcl12" (local, 12 h)
  clockReal: false,                // the clock shows real time (tagged IRL) instead of the game's
  helpMenuDockEm: 44,              // HELP's chapter menu sits beside the text (and stays open) when the page is this wide, em; narrower, it opens over the text
})
const DEFAULTS = { ...SETTINGS }

// The MFD data bar's fields (as real units' data bar, docs/references/clock.md): label, what it is, and its text from
// the flight state s and the flight plan p. "---" when there's nothing to show (no leg, no speed).
// LATER: fuel (FOB, END), safe altitudes (ESA, MSA) and VSR, once there's fuel data and a terrain database.
const navOf = s => (s && s.nav && !s.nav.noPos ? s.nav : null)
const lr = x => (x < 0 ? "L" : "R")
export const DATA_FIELDS = {
  GS: { desc: "ground speed", text: s => { const v = s && s.fields && s.fields.gs; return num(v) ? Math.round(v * KT) + "KT" : "---" } },
  TAS: { desc: "true airspeed", text: s => { const v = s && s.fields && s.fields.tas; return num(v) ? Math.round(v * KT) + "KT" : "---" } },
  TRK: { desc: "ground track", text: s => brgText(s && s.fields && s.fields.track) },
  DTK: { desc: "desired track (the leg's course)", text: s => brgText((navOf(s) || {}).dtk) },
  TKE: { desc: "track angle error (track off the desired track)", text: s => {
    const n = navOf(s), t = s && s.fields && s.fields.track
    if (!(n && num(n.dtk) && num(t))) return "---"
    const e = (t - n.dtk + 540) % 360 - 180
    return Math.abs(Math.round(e)) + "°" + (Math.round(e) ? lr(e) : "")
  } },
  XTK: { desc: "cross-track error (off the leg: L / R)", text: s => {
    const n = navOf(s)
    return n && num(n.xtk) ? (Math.abs(n.xtk) / 1852).toFixed(Math.abs(n.xtk) < 18520 ? 2 : 1) + "NM" + (Math.abs(n.xtk) >= 5 ? " " + lr(n.xtk) : "") : "---"
  } },
  BRG: { desc: "bearing to the waypoint", text: s => brgText((navOf(s) || {}).brg) },
  DIS: { desc: "distance to the waypoint", text: s => { const n = navOf(s); return n && num(n.dis) ? nm(n.dis) + "NM" : "---" } },
  DTG: { desc: "distance to go (to the plan's end)", text: (s, p) => { const d = distToGo(s, p); return num(d) ? nm(d) + "NM" : "---" } },
  ETE: { desc: "time to the waypoint", text: s => { const n = navOf(s); return n && num(n.ete) ? hms(n.ete, true) : "---" } },
  ETA: { desc: "arrival time at the waypoint", text: s => { const n = navOf(s); return n && num(n.ete) ? clockText(s, { ahead: n.ete, sim: true }).text : "---" } },
  DEST: { desc: "destination (the plan's last waypoint)", text: (s, p) => {
    const w = arr(p && p.waypoints), n = navOf(s)
    return n && n.direct && !(p && p.activeIndex) ? n.to : w.length ? w[w.length - 1].ident : "---"
  } },
  FLT: { desc: "flight timer", text: s => { const f = s && s.clock && s.clock.flight; return f && f.known ? hms(f.t, true) : "---" } },
}

// What the SYS page offers, in its order: SETUP (as a real unit's setup page) and DEBUG (ours only). Each takes one
// of `values` (shown through `text`); the knob / arrows step through them.
export const USER_SETTINGS = {
  SETUP: [
    { key: "theme", label: "Display theme", values: ["auto", "day", "night"],
      text: v => ({ auto: "AUTO (time of day)", day: "DAY", night: "NIGHT" })[v] },
    { key: "timeFormat", label: "Time format", values: ["utc", "lcl24", "lcl12"],
      text: v => ({ utc: "UTC", lcl24: "LOCAL 24H", lcl12: "LOCAL 12H" })[v] },
    { key: "clockReal", label: "Clock", values: [false, true], text: v => v ? "REAL TIME (IRL)" : "GAME TIME",
      note: "Game time follows the game's time of day (it stands still when the game's clock is stopped: STOP). Timers always count game time." },
    ...[1, 2, 3, 4].map(n => ({ key: "dataField" + n, label: "Data bar field " + n, values: Object.keys(DATA_FIELDS),
      text: v => v + "  " + DATA_FIELDS[v].desc })),
  ],
  DEBUG: [
    { key: "repeatPlan", label: "Repeat flight plan", values: [false, true], text: v => v ? "ON" : "OFF",
      note: "Past the last waypoint the plan starts over (A B C D A flies the square again). Real units stop at the end." },
    { key: "infiniteFuel", label: "Infinite fuel", values: [false, true], text: v => v ? "ON" : "OFF",
      note: "Fuel tanks and batteries stay at the level they had when this went on (empty tanks stay empty, the weight stays the same)." },
    { key: "radioOff", label: "Radio", values: [false, true], text: v => v ? "OFF" : "ON",
      note: "OFF: the radios receive nothing and make no sound; no speech is made. The frequencies and volume are kept." },
    { key: "cabinFilter", label: "Cabin sound filter", values: ["plane"].concat(Array.from({ length: 11 }, (_, i) => i / 10)),
      text: v => v === "plane" ? "PLANE'S OWN" : v.toFixed(1),
      note: "How muffled the sound is from inside: 0 not at all, 1 full. PLANE'S OWN: what the plane mod sets." },
  ],
}

// what's left to fly: to the active waypoint, then the plan's legs after it (a direct-to off the plan: that alone)
function distToGo(s, p) {
  const n = navOf(s)
  if (!(n && num(n.dis))) return null
  const w = arr(p && p.waypoints), at = p && p.activeIndex   // (1-based: waypoint at is the one flown to)
  let d = n.dis
  if (at) for (let i = at; i < w.length; i++) d += w[i].legDis || 0
  return d
}

// "1:02:03"; short: "12:03" below an hour (m:ss), as real units' ETE
export function hms(sec, short) {
  if (!num(sec)) return "--:--:--"
  const t = Math.max(0, Math.floor(sec)), h = Math.floor(t / 3600), m = Math.floor(t / 60) % 60, ss = t % 60
  const p2 = x => String(x).padStart(2, "0")
  return short && !h ? m + ":" + p2(ss) : h + ":" + p2(m) + ":" + p2(ss)
}
// The clock (Lua clock.lua, state.clock), as SETTINGS.timeFormat / clockReal say: { text, tag } with tag "UTC" / "LCL",
// "IRL" for real time, "STOP" when the game's clock stands still. Options: `withSec`; `sim`: game time whatever the
// setting (all we work out ourselves is game time, AGENTS.md: ETA, departure time); `ahead`: seconds from now (ETA);
// `at`: a stored game time instead of now, UTC seconds of the day (the departure time).
export function clockText(s, { ahead = 0, withSec = false, sim = false, at = null } = {}) {
  const real = SETTINGS.clockReal && !sim && at === null
  const c = s && s.clock, src = c && (real ? c.real : c.sim)
  const utcFmt = SETTINGS.timeFormat === "utc"
  const off = !src ? null : num(src.offset) ? src.offset : num(src.localS) && num(src.utc) ? (src.localS - src.utc) / 3600 : null
  const utc = at !== null ? at : src && src.utc
  let t = utcFmt ? utc : at === null && src && num(src.localS) ? src.localS : num(utc) && num(off) ? utc + off * 3600 : null
  if (!num(t)) t = null
  const tags = [utcFmt ? "UTC" : "LCL"]
  if (real) tags.push("IRL")
  else if (src && !src.running) tags.push("STOP")
  if (!num(t)) return { text: withSec ? "--:--:--" : "--:--", tag: tags.join(" ") }
  t = ((Math.floor(t + ahead) % 86400) + 86400) % 86400
  let h = Math.floor(t / 3600), suffix = ""
  if (SETTINGS.timeFormat === "lcl12") { suffix = h < 12 ? "a" : "p"; h = h % 12 || 12 }
  const p2 = x => String(x).padStart(2, "0")
  return { text: (SETTINGS.timeFormat === "lcl12" ? String(h) : p2(h)) + ":" + p2(Math.floor(t / 60) % 60) + (withSec ? ":" + p2(t % 60) : "") + suffix,
    tag: tags.join(" ") }
}

// Flying with others (SYS NETWORK, sys.vue): the stored Flight server address ("" = not joined) and the name the others
// see; Lua's net.lua reads the same two settings and does the connecting. How the link is: state.net.
export const NET = reactive({ server: "", name: "" })
export function setNet(server, name) {
  NET.server = server; NET.name = name
  storeSetting("netName", name || null)
  storeSetting("netServer", server || null)
}

// the versions Lua reports (core.lua versions()), for the SYS page's STATUS
export const SYS = reactive({ versions: {} })

// Lua's 'BeamNGFlightSettings' message: apply what the user changed over the defaults (unknown keys and values that
// aren't on offer are ignored: an old file never breaks the panel)
export function applySettings(msg) {
  const vals = (msg && msg.values) || {}
  NET.server = typeof vals.netServer === "string" ? vals.netServer : ""
  NET.name = typeof vals.netName === "string" ? vals.netName : ""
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
// the radios: beamngFlight_core.radio(cmd, a, n) (lua/ge/extensions/beamngFlight/radio.lua): 'get', 'standby' /
// 'active' kHz, 'swap', 'volume' 0-1, 'squelch' true / false; n = the COM (default 1)
export function radio(cmd, a, n) {
  core("radio", [JSON.stringify(cmd)].concat(a !== undefined ? [JSON.stringify(a)] : []).concat(n !== undefined ? [String(Number(n))] : []))
}
// the radio's audio out reports trouble (radio/radio.js; null when fine), shown on the PFD's status line
export function radioAudio(err) { core("radioAudio", [err ? JSON.stringify(String(err)) : "nil"]) }
// the radio's audio out needs a spoken item (lua/ge/extensions/beamngFlight/speech.lua) in about inS seconds; it comes
// back on 'BeamNGFlightSpeech'
export function speechWant(key, inS) { core("speechWant", [JSON.stringify(String(key)), String(Math.max(0, Number(inS) || 0))]) }
// the autopilot: beamngFlight_core.ap(cmd, number) (lua/ge/extensions/beamngFlight/autopilot.lua)
export function ap(cmd, arg) { core("ap", [JSON.stringify(cmd)].concat(arg !== undefined ? [String(Number(arg))] : [])) }
// a plane mod's page in the game's mod repository, by its repository id (the HELP page's plane links, #89):
// beamngFlight_core.showMod(id)
export function showMod(id) { core("showMod", [JSON.stringify(String(id))]) }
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
  if (cmd === "set") { SETTINGS[key] = value === null ? DEFAULTS[key] : value; storeSetting(key, value === DEFAULTS[key] ? null : value); return }
  core("settings", [JSON.stringify(cmd)])
}
// store a value in settings.json as it is (null: remove it), without SETTINGS: for what isn't one of USER_SETTINGS
// (the layout, layout.js) and for dropping old keys
export function storeSetting(key, value) {
  core("settings", ['"set"', JSON.stringify(key), value === null || value === undefined ? "nil" : JSON.stringify(value)])
}
// the radar altimeter's zero for this plane: 'set' (parked: the current height becomes 0) or 'clear'
export function raZero(cmd) { core("raZero", [JSON.stringify(cmd)]) }
// the timers (UTIL page): beamngFlight_core.timer(cmd, arg) (lua/ge/extensions/beamngFlight/clock.lua)
export function timer(cmd, arg) { core("timer", [JSON.stringify(cmd)].concat(arg !== undefined ? [String(Number(arg))] : [])) }
// the UI layouts (the Getting Started panel, welcome.vue): 'list', or 'fresh' (arg: app names, comma-separated),
// 'copy' / 'use' (arg: a layout's file); answered with 'BeamNGFlightLayouts' (core.lua M.layout)
export function layout(cmd, arg) { core("layout", [JSON.stringify(cmd)].concat(arg !== undefined ? [JSON.stringify(String(arg))] : [])) }
// the planes to start with (the Getting Started panel); answered with 'BeamNGFlightPlanes' (core.lua M.planes)
export function planes() { core("planes", []) }
// the app tells Lua it's open (true) or closed (false)
export function hello(on) { core("hello", [String(on)]) }

// The HELP page's place (mfd/help.vue), kept here so it survives switching MFD pages: the chapter shown ("quick" =
// the quick reference), whether its menu is open, and how far each chapter is scrolled (px).
export const HELP = reactive({ chapter: "quick", menu: false, top: {} })

// The Getting Started panel (welcome.vue): open or not. It opens by itself at each UI load until the player ticks
// "Don't show this again" (`off`, stored as WELCOME_OFF in settings.json); the settings panel and HELP open it again.
// `decided`: the start of this UI load has been handled (the settings come again after a Lua reload: not a new start).
export const WELCOME = reactive({ open: false, off: false, decided: false })
export const WELCOME_OFF = "gettingStartedOff"
export function setWelcomeOff(on) { WELCOME.off = on; storeSetting(WELCOME_OFF, on ? true : null) }

// The settings panel (settingsPanel.vue): open or not, and its tab ("general", "instruments", "layouts")
export const PANEL = reactive({ open: false, tab: "general" })

// The wheel over a window (the settings panel, Getting Started): scrolls the [data-scroll] part under the pointer.
// Bound with .prevent.stop, so the game's camera doesn't zoom (as over the MFD).
export function scrollWheel(e) {
  const el = e.target && e.target.closest && e.target.closest("[data-scroll]")
  if (el) el.scrollTop += e.deltaY
}
