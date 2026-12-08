// The instrument layout (#9): where each part of the full-screen app sits and how big it is, the player's own,
// kept in settings.json (key "layout", one JSON string) through Lua's settings store.
//
// Each placed part (placed.vue: PFD, autopilot, MFD, the dock icon) has an entry:
//   w      its width, in % of the screen's HEIGHT (vh), so a part keeps its size on a wider or narrower screen
//   ax, x  horizontal anchor and offset: "l" left edge x vh from the screen's left, "r" right edge x vh from the right,
//          "c" its centre x vh right of the screen's centre (negative: left)
//   ay, y  the same vertically: "t" top, "b" bottom, "c" centre (positive: down)
//   min    minimized: not drawn; its tab on the dock (dock.vue) brings it back
//   fold   folded to its top bars (the MFD's own button: page bar and data bar stay, the page and softkeys go)
// Positions are in vh too, so parts placed side by side stay side by side whatever the screen's shape. A drag ends
// with the part anchored to the third of the screen it's in (fromRect), so on a different screen it keeps its corner.
// Edit mode (LAYOUT.editing) shows handles on every part; the dock, the settings panel and the beamngFlight_layoutEdit
// input action (Alt+9) open it.
import { reactive } from "vue"
import { storeSetting } from "./common.js"

// the defaults: PFD bottom middle, the autopilot left of it, the MFD top right (as before #9), the dock left of the
// autopilot. Widths from the old fixed layout at 1080 px: PFD 28 vh high at 500:360, AP 330 px, MFD 40 vh high at 4:3.
export const LAYOUT_DEFAULTS = {
  pfd: { w: 38.9, ax: "c", x: 0, ay: "b", y: 1 },
  ap: { w: 30.6, ax: "c", x: -35.85, ay: "b", y: 1 },
  mfd: { w: 53.3, ax: "r", x: 1, ay: "t", y: 1 },
  dock: { w: 3.2, ax: "c", x: -54, ay: "b", y: 1 },
}
export const SNAP_PX = 8     // a dragged edge this close to a screen edge, a centre line or another part's edge snaps to it
export const GAP_VH = 1      // snapping also offers this gap from screen edges and between parts

const clone = o => JSON.parse(JSON.stringify(o))

export const LAYOUT = reactive({
  items: clone(LAYOUT_DEFAULTS),
  editing: false,
  screen: { w: window.innerWidth, h: window.innerHeight, safe: 0 },   // safe: the game's UI safe zone, px (readScreen)
  guides: [],                // snap lines shown while dragging: { x } or { y }, px
  blockers: [],              // other UI apps that take clicks over the screen above ours: { name, x, y, w, h }, px
})
// The window's size and the game's UI safe zone: a margin the game keeps round its apps on every side (a player
// setting, for screens that cut their edges; the game's ui-vue App.vue sets it as --safezone on the document's root).
// Our parts may go past it, up to the window's edge; snapping offers its edges (snapTargets).
export function readScreen() {
  const safe = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--safezone")) || 0
  const s = LAYOUT.screen
  if (s.w !== window.innerWidth || s.h !== window.innerHeight || s.safe !== safe) {
    LAYOUT.screen = { w: window.innerWidth, h: window.innerHeight, safe }
  }
}

// Other UI apps whose frame takes clicks and sits above ours, where they do (shown in edit mode as zones, and as a
// warning on a part under one). The game stacks the apps in the layout's order (each in an .overlay-item, all at the
// same z-index), and an interactive app's frame (.ui-app-host) takes every click in its box, empty parts included;
// an Angular app's .ui-angular-app-slot inside it does too (docs/QUIRKS.md). Apps stacked before ours are under it
// and can't block. Small clickable parts inside an app that lets clicks through are not counted.
export function findBlockers(rootEl) {
  const ourItem = rootEl && rootEl.closest(".overlay-item")
  if (!ourItem || !ourItem.parentElement) return []
  const items = Array.from(ourItem.parentElement.children), ourAt = items.indexOf(ourItem)
  const takes = el => !!el && getComputedStyle(el).pointerEvents !== "none"
  const out = []
  for (const host of document.querySelectorAll(".ui-app-host")) {
    if (host.contains(rootEl)) continue
    if (items.indexOf(host.closest(".overlay-item")) <= ourAt) continue   // (under ours, or not in the same stack)
    if (!takes(host) && !takes(host.querySelector(":scope > .ui-angular-app-slot"))) continue
    const r = host.getBoundingClientRect()
    if (r.width >= 1 && r.height >= 1) out.push({ name: host.dataset.appName || "another UI app", x: r.x, y: r.y, w: r.width, h: r.height })
  }
  return out
}

// each part's last drawn rectangle (px), for the others to snap to; not reactive (read only while dragging)
export const RECTS = {}

const num = x => typeof x === "number" && isFinite(x)
function valid(e) {
  return e && num(e.w) && e.w > 0 && e.w <= 400 && ["l", "c", "r"].includes(e.ax) && num(e.x)
    && ["t", "c", "b"].includes(e.ay) && num(e.y)
}

// the stored layout, from Lua's 'BeamNGFlightSettings' (common.js applySettings). Applied once per UI session: after
// that the UI owns it, so the echo of an earlier save can't move a part back mid-drag. Before #9 the SYS page stored
// the PFD's and MFD's heights (pfdHeightVh, mfdHeightVh): carried over once, then forgotten.
let loaded = false
export function applyLayout(vals) {
  if (loaded) return
  loaded = true
  let saved = null
  try { saved = vals.layout ? JSON.parse(vals.layout) : null } catch (e) { console.warn("beamngFlight: bad stored layout, using the default", e) }
  for (const id of Object.keys(LAYOUT_DEFAULTS)) {
    const e = saved && saved[id]
    LAYOUT.items[id] = valid(e) ? { w: e.w, ax: e.ax, x: e.x, ay: e.ay, y: e.y, min: !!e.min, fold: !!e.fold } : clone(LAYOUT_DEFAULTS[id])
  }
  if (!saved && (num(vals.pfdHeightVh) || num(vals.mfdHeightVh))) {
    if (num(vals.pfdHeightVh)) {
      const it = LAYOUT.items
      it.pfd.w = vals.pfdHeightVh * 500 / 360
      it.ap.x = -(it.pfd.w / 2 + 1.1 + it.ap.w / 2)   // (beside the PFD, as before)
      it.dock.x = it.ap.x - it.ap.w / 2 - 1.1 - it.dock.w / 2
    }
    if (num(vals.mfdHeightVh)) LAYOUT.items.mfd.w = vals.mfdHeightVh * 4 / 3
    saveLayout()
    storeSetting("pfdHeightVh", null)
    storeSetting("mfdHeightVh", null)
  }
}

export function saveLayout() { storeSetting("layout", JSON.stringify(LAYOUT.items)) }

export function resetLayout() {
  LAYOUT.items = clone(LAYOUT_DEFAULTS)
  saveLayout()
}

// part id's rectangle in px, for its height h (px) once its width is known: hOf(wPx). Kept on the screen.
export function rectOf(id, hOf) {
  const e = LAYOUT.items[id], W = LAYOUT.screen.w, H = LAYOUT.screen.h, vh = H / 100
  const w = Math.min(e.w * vh, W), h = Math.min(hOf(w), H)
  let x = e.ax === "l" ? e.x * vh : e.ax === "r" ? W - e.x * vh - w : W / 2 + e.x * vh - w / 2
  let y = e.ay === "t" ? e.y * vh : e.ay === "b" ? H - e.y * vh - h : H / 2 + e.y * vh - h / 2
  x = Math.max(0, Math.min(W - w, x)); y = Math.max(0, Math.min(H - h, y))
  return { x, y, w, h }
}

// the entry for a rectangle (px), anchored to the third of the screen its centre is in. A part whose height changes
// (grows: the autopilot, a line under it) is never centred vertically: its top stays put, or its bottom in the lower
// third, so it grows away from the screen's nearer edge.
export function fromRect(id, r, grows) {
  const W = LAYOUT.screen.w, H = LAYOUT.screen.h, vh = H / 100
  const cx = r.x + r.w / 2, cy = r.y + r.h / 2
  const ax = cx < W / 3 ? "l" : cx > W * 2 / 3 ? "r" : "c"
  const ay = cy > H * 2 / 3 ? "b" : cy < H / 3 || grows ? "t" : "c"
  const x = ax === "l" ? r.x : ax === "r" ? W - r.x - r.w : cx - W / 2
  const y = ay === "t" ? r.y : ay === "b" ? H - r.y - r.h : cy - H / 2
  const round = v => Math.round(v / vh * 100) / 100
  Object.assign(LAYOUT.items[id], { w: round(r.w), ax, x: round(x), ay, y: round(y) })
}

// Snapping: the shift (px) that brings the nearest of `edges` (positions along one axis) onto the nearest target
// within SNAP_PX, and the target it snapped to; { d: 0 } when none is near. Targets: the screen's edges (and GAP_VH
// in from them), the game's safe zone's edges, the centre line, and the other visible parts' edges and centres (and
// GAP_VH beside them).
export function snapTargets(id, axis) {
  const W = axis === "x" ? LAYOUT.screen.w : LAYOUT.screen.h, gap = GAP_VH * LAYOUT.screen.h / 100
  const t = [0, gap, W / 2, W - gap, W]
  const safe = LAYOUT.screen.safe
  if (safe > 0) t.push(safe, W - safe)
  for (const [other, r] of Object.entries(RECTS)) {
    if (other === id || !r || (LAYOUT.items[other] && LAYOUT.items[other].min)) continue
    const a = axis === "x" ? r.x : r.y, len = axis === "x" ? r.w : r.h
    t.push(a, a + len, a + len / 2, a - gap, a + len + gap)
  }
  return t
}
export function snap(edges, targets) {
  let best = { d: 0, at: null, dist: SNAP_PX + 1 }
  for (const e of edges) for (const t of targets) {
    const dist = Math.abs(t - e)
    if (dist < best.dist) best = { d: t - e, at: t, dist }
  }
  return best.at === null ? { d: 0, at: null } : best
}
