<!-- MFD page MAP: the moving map (docs/feature-specs/nav-unit.md "The map", #30). Canvas 2D, drawn in software (the
     UI has no GPU: docs/QUIRKS.md), at DRAW_HZ, not on every state message. Azimuthal equidistant around the plane
     (true distances and bearings from it; a straight line from the plane is the great circle), plane in the middle,
     `range` nm from it to the nearer edge. Track up turns the map so the ground track points up (heading below
     ~5 kt, when there's no track). Airports and runways come from GE ('BeamNGFlightMap', beamngFlight/map.lua), asked
     only when the plane has moved past a margin or the range changed. Every colour comes from MAP_STYLES.
     The map is an ordered list of named layers (LAYERS, bottom to top: ground, rings, runways, airports, route, track
     vector, pick, plane, text), each drawn from one frame object; the ground (base map and terrain shading, #32) is one
     north-up picture drawn in mapBase.js only when it's stale, turned and shifted each frame.
     Clicking picks what's under the pointer (#16), as a real unit's map pointer does: a flight plan waypoint, else an
     airport, within SETTINGS.mapPickPx; on open map, the lat / lon there. The pick ('pick' event, `pick` prop, kept
     by mfd.vue) flashes its label and shows in the readout at the bottom; the MFD's softkeys act on it. A right click
     drops it. -->
<template>
  <div class="bnf-mapwrap">
    <canvas ref="canvas" class="bnf-map" @click="click" @contextmenu.prevent="emit('pick', null)" />
    <div v-if="pick" class="readout">{{ readout }}</div>
  </div>
</template>

<script setup>
import { ref, shallowRef, computed, watch, onMounted, onBeforeUnmount } from "vue"
import { useEvents } from "@/services/events"
import { SETTINGS, num, arr, pad3, nm, brgText, distance, bearing, destination, latLonText, mapView, terrain } from "../shared/common.js"
import { MAP_STYLES } from "../shared/mapStyle.js"
import { zoomFor, drawBaseTiles, drawTerrain, boxAround, tilesAnswer, askTiles, askCredits, imageryCredits, onTileLoaded, tilesError } from "./mapBase.js"

const props = defineProps({
  state: { type: Object, default: null },
  range: { type: Number, default: 20 },        // nm, plane to the nearer edge
  trackUp: { type: Boolean, default: true },
  theme: { type: String, default: "night" },
  showAll: { type: Boolean, default: false },  // heliports shown (the nearest list's HELI): ask again when it changes
  plan: { type: Object, default: null },        // the flight plan ('BeamNGFlightPlan'): its legs and the active one
  pick: { type: Object, default: null },        // what the pointer picked: { kind: 'plan' | 'airport' | 'user', ident, lat, lon }
  // the layers that can be turned on / off: base map 'off' / 'map' (topographic) / 'sat', terrain shading, track
  // vector look-ahead in s (0: off)
  layers: { type: Object, default: () => ({ base: "off", terrain: false, trackS: 60 }) },
})
const emit = defineEmits(["pick"])

const DRAW_HZ = 12
const ASK_RADIUS = 1.8    // ask for airports this many ranges around the plane (the corners are ~1.67 out)
const ASK_MOVED = 0.3     // ask again once the plane is this many ranges from where it last asked
const NM = 1852
// declutter by range (nm, the view's range): idents shown up to these, symbols up to these
const LABEL_UP_TO = { L: 200, M: 100, S: 20, W: 20, H: 5 }
const SYMBOL_UP_TO = { L: 1e9, M: 1e9, S: 100, W: 100, H: 20 }

const canvas = ref(null)
let ctx = null
const data = shallowRef(null)   // the last 'BeamNGFlightMap'
let asked = null                // { lat, lon, range, showAll } of the last ask

const events = useEvents()
events.on("BeamNGFlightMap", d => { data.value = d && !d.error ? d : null; if (d && d.error) asked = null })

function fields() { return (props.state && props.state.fields) || {} }

// what was drawn where in the last frame, for clicks: plan waypoints first (they win a tie), then airports
let hits = []
let view = null   // the last frame's projection: { lat, lon, rot, pxPerM, cx, cy }

function click(e) {
  if (!view) return
  const el = canvas.value, r = el.getBoundingClientRect()
  // (the UI may scale the app: from screen pixels to the canvas's own)
  const x = (e.clientX - r.left) * el.clientWidth / r.width, y = (e.clientY - r.top) * el.clientHeight / r.height
  let best = null, bestD = SETTINGS.mapPickPx
  for (const h of hits) {
    const d = Math.hypot(h.x - x, h.y - y)
    if (d < bestD - (best && best.kind === "plan" && h.kind !== "plan" ? 3 : 0)) { best = h; bestD = d }
  }
  if (creditBox && x >= creditBox.x0 && y >= creditBox.y0 && y <= creditBox.y1) { creditsOpen = !creditsOpen; return draw() }
  if (best) return emit("pick", { kind: best.kind, ident: best.ident, lat: best.lat, lon: best.lon, airport: best.airport })
  // open map: the lat / lon under the pointer (azimuthal equidistant, so pixels from the plane are true distance)
  const dx = x - view.cx, dy = y - view.cy
  const [lat, lon] = destination(view.lat, view.lon, Math.hypot(dx, dy) / view.pxPerM, Math.atan2(dx, -dy) * 180 / Math.PI + view.rot * 180 / Math.PI)
  emit("pick", { kind: "user", ident: null, lat, lon })
}

// the readout under the map: what's picked, and its bearing / distance from the plane
const readout = computed(() => {
  const p = props.pick, f = fields()
  if (!p) return ""
  const what = p.kind === "user" ? latLonText(p.lat, p.lon) : p.ident + (p.kind === "plan" ? "  (in plan)" : "")
  if (!(num(f.lat) && num(f.lon))) return what
  return what + "   " + brgText(bearing(f.lat, f.lon, p.lat, p.lon)) + "  " + nm(distance(f.lat, f.lon, p.lat, p.lon)) + " nm"
})

// ask GE for the airports around the plane when the view has moved past the margin, the range or the filter changed
function maybeAsk() {
  const f = fields()
  if (!(num(f.lat) && num(f.lon))) return
  const r = props.range * NM
  if (asked && asked.range === props.range && asked.showAll === props.showAll &&
    distance(asked.lat, asked.lon, f.lat, f.lon) < ASK_MOVED * r) return
  asked = { lat: f.lat, lon: f.lon, range: props.range, showAll: props.showAll }
  mapView(f.lat, f.lon, r * ASK_RADIUS)
}

function fit() {
  const el = canvas.value
  const dpr = window.devicePixelRatio || 1
  const cw = Math.max(1, Math.round(el.clientWidth * dpr)), ch = Math.max(1, Math.round(el.clientHeight * dpr))
  if (el.width !== cw || el.height !== ch) { el.width = cw; el.height = ch }
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
  return { w: cw / dpr, h: ch / dpr }
}

function haloText(str, x, y, st, align, base) {
  ctx.font = st.font; ctx.textAlign = align || "left"; ctx.textBaseline = base || "middle"
  ctx.lineJoin = "round"; ctx.strokeStyle = st.halo; ctx.lineWidth = st.haloWidth || 3
  ctx.strokeText(str, x, y)
  ctx.fillStyle = st.color; ctx.fillText(str, x, y)
}

// the picked item's label: flashes between the label inverted (a box in the text's colour, the text in the
// background's) and the label as normal with a thin box around it, SETTINGS.mapPickFlashMs each way
function pickedText(str, x, y, st, bg) {
  ctx.font = st.font; ctx.textAlign = "left"; ctx.textBaseline = "middle"
  const w = ctx.measureText(str).width, hgt = parseInt(st.font.match(/(\d+)px/)[1], 10) + 4
  const bx = Math.round(x) - 2.5, by = Math.round(y - hgt / 2) - 0.5
  if (Math.floor(Date.now() / SETTINGS.mapPickFlashMs) % 2 === 0) {
    ctx.fillStyle = st.color; ctx.fillRect(bx, by, w + 5, hgt)
    ctx.fillStyle = bg; ctx.fillText(str, x, y)
  } else {
    haloText(str, x, y, st)
    ctx.strokeStyle = st.color; ctx.lineWidth = 1; ctx.strokeRect(bx, by, w + 5, hgt)
  }
}

// ---- the ground canvas (mapBase.js): base map and terrain, north up, redrawn only when needed ----------------------
const ground = { canvas: null, lat: null, lon: null, range: null, key: "", alt: null, at: 0, half: 0, dirty: true }
let missingTiles = [], askedTilesAt = 0
let terrainData = null, terrainAskedAt = 0
onTileLoaded(() => { ground.dirty = true })
events.on("BeamNGFlightTiles", d => { tilesAnswer(d); ground.dirty = true })
let terrainError = null
events.on("BeamNGFlightTerrain", d => { terrainData = d && !d.error ? d : null; terrainError = (d && d.error) || null; ground.dirty = true })
const GROUND_MOVED = 0.05     // redraw once the plane is this many ranges from where it was drawn
const GROUND_MARGIN = 1.25    // the ground canvas reaches this far past the view's corners (room to move)
const GROUND_MIN_MS = 500     // redraw at most this often for new tiles, terrain or altitude (moves and range: at once)
const GROUND_ALT_FT = 20      // the terrain colours are redrawn when the altitude changed this much
const ASK_TILES_MS = 500, ASK_TERRAIN_MS = 1000

function groundKey(S) { return [props.layers.base, props.layers.terrain, props.theme, props.range].join() }

// (re)draws the ground canvas when it's stale; returns it, or null when there's nothing to draw
function groundCanvas(F) {
  const L = props.layers
  if (L.base === "off" && !L.terrain) return null
  const f = F.f, S = F.S, now = performance.now()
  const key = groundKey(S)
  const moved = ground.lat === null || distance(ground.lat, ground.lon, f.lat, f.lon) > GROUND_MOVED * props.range * NM
  const altMoved = L.terrain && num(f.alt) && (ground.alt === null || Math.abs(f.alt - ground.alt) / 0.3048 > GROUND_ALT_FT)
  const soft = (ground.dirty || altMoved) && now - ground.at > GROUND_MIN_MS
  if (!(moved || key !== ground.key || soft || !ground.canvas)) return ground.canvas
  const t0 = performance.now()
  const dpr = window.devicePixelRatio || 1
  const half = Math.hypot(F.w, F.h) / 2 * GROUND_MARGIN   // CSS px, centre to edge
  const size = Math.ceil(half * 2 * dpr)
  if (!ground.canvas) ground.canvas = document.createElement("canvas")
  const c = ground.canvas
  if (c.width !== size || c.height !== size) { c.width = size; c.height = size }
  const g = c.getContext("2d")
  g.setTransform(1, 0, 0, 1, 0, 0); g.clearRect(0, 0, size, size); g.setTransform(dpr, 0, 0, dpr, 0, 0)
  const pxPerM = F.pxPerM
  function project(lat, lon) {   // north up, the plane (now) in the middle
    const d = distance(f.lat, f.lon, lat, lon) * pxPerM, a = bearing(f.lat, f.lon, lat, lon) * Math.PI / 180
    return [half + d * Math.sin(a), half - d * Math.cos(a)]
  }
  if (L.base !== "off") {
    const z = zoomFor(f.lat, pxPerM)
    const box = boxAround(f.lat, f.lon, half / pxPerM)
    const got = drawBaseTiles(g, L.base, z, box, project, (S.base[L.base] || {}).filter || "")
    missingTiles = got.missing
    tileStat = got
    if (L.base === "sat" && (moved || key !== ground.key)) askCredits(boxAround(f.lat, f.lon, props.range * NM * 1.7))
    if (S.base.dim) { g.fillStyle = S.base.dim; g.fillRect(0, 0, half * 2, half * 2) }
  } else { missingTiles = []; tileStat = null }
  terrainStat = L.terrain && terrainData && num(f.alt) ? drawTerrain(g, terrainData, f.alt, project, S.terrain, half, half, Math.hypot(F.w, F.h) / 2) : null
  Object.assign(ground, { lat: f.lat, lon: f.lon, key, alt: num(f.alt) ? f.alt : null, at: now, half, dirty: false })
  const ms = performance.now() - t0
  gperf.n++; gperf.sum += ms; gperf.max = Math.max(gperf.max, ms)
  return c
}
let gperf = { n: 0, sum: 0, max: 0 }
let tileStat = null, terrainStat = null   // the last ground redraw's counts (drawBaseTiles, drawTerrain): the status

// The ground layers' status, top left under the orientation, as real units label an active terrain / topo layer:
// its name, and what it's doing when it isn't plainly showing (loading, nothing to show, an error).
function groundStatus() {
  const L = props.layers, out = []
  if (L.base !== "off") {
    const name = L.base === "sat" ? "SAT" : "TOPO"
    if (tilesError()) out.push(name + "  no tiles: " + tilesError())
    else if (!tileStat || !tileStat.total) out.push(name + "  waiting")
    else if (tileStat.shown < tileStat.total) out.push(name + "  loading " + tileStat.shown + "/" + tileStat.total)
    else out.push(name)
  }
  if (L.terrain) {
    const t = terrainStat
    if (terrainError) out.push("TERRAIN  " + terrainError)
    else if (!num(fields().alt)) out.push("TERRAIN  no altitude")
    else if (!terrainData || !t) out.push("TERRAIN  waiting")
    else if (terrainData.pending && t.known < t.total) out.push("TERRAIN  loading " + Math.floor(100 * t.known / t.total) + "%")
    else if (!t.known) out.push("TERRAIN  no ground heights here")
    else if (!t.red && !t.yellow) out.push("TERRAIN  all > 1000 ft below")
    else out.push("TERRAIN")
  }
  return out
}

// ask Lua for missing tiles and the terrain grid, now and then while those layers are on
function askGround() {
  const f = fields(), now = performance.now()
  if (!(num(f.lat) && num(f.lon))) return
  if (props.layers.base !== "off" && missingTiles.length && now - askedTilesAt > ASK_TILES_MS) {
    askedTilesAt = now
    askTiles(missingTiles)
  }
  if (props.layers.terrain && now - terrainAskedAt > ASK_TERRAIN_MS) {
    terrainAskedAt = now
    terrain(f.lat, f.lon, props.range * NM * ASK_RADIUS)
  }
}

// ---- the layers, bottom to top: each draws from the frame F (map.vue draw) -------------------------------------
// ground: the base map and terrain (one picture, turned and shifted to where the plane is now)
function layerGround(F) {
  const c = groundCanvas(F)
  if (!c) return
  const { ctx, cx, cy } = F
  const p = F.project(ground.lat, ground.lon)
  ctx.save()
  ctx.translate(p[0], p[1]); ctx.rotate(-F.rot)
  ctx.drawImage(c, -ground.half, -ground.half, ground.half * 2, ground.half * 2)
  ctx.restore()
}

// range rings: half and full range
function layerRings(F) {
  const { ctx, S, cx, cy } = F
  ctx.strokeStyle = S.rings.color; ctx.lineWidth = S.rings.width; ctx.setLineDash(S.rings.dash)
  const R = props.range * NM * F.pxPerM
  for (const k of [0.5, 1]) { ctx.beginPath(); ctx.arc(cx, cy, R * k, 0, 2 * Math.PI); ctx.stroke() }
  ctx.setLineDash([])
  haloText(fmtRange(props.range / 2), cx + R * 0.5 * Math.SQRT1_2 + 3, cy - R * 0.5 * Math.SQRT1_2, { ...S.text, color: S.rings.label }, "left")
}

// runways: lines between their ends
function layerRunways(F) {
  const d = data.value
  if (!d) return
  const { ctx, S } = F
  const rw = arr(d.rw)
  ctx.strokeStyle = S.runway.color; ctx.lineWidth = S.runway.width; ctx.lineCap = "round"
  ctx.beginPath()
  for (let i = 0; i + 3 < rw.length; i += 4) {
    const a = F.project(rw[i], rw[i + 1]), b = F.project(rw[i + 2], rw[i + 3])
    if (!F.onScreen(a) && !F.onScreen(b)) continue
    ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1])
  }
  ctx.stroke()
}

// airports: symbols, then idents (so no symbol covers a label); a plan waypoint's ident is the route layer's
function layerAirports(F) {
  const d = data.value
  if (!d) return
  const { ctx, S } = F
  const pick = props.pick
  const idents = arr(d.ident), la = arr(d.la), lo = arr(d.lo), k = arr(d.k)
  const labels = []
  const inPlan = new Set(arr(props.plan && props.plan.waypoints).map(w => w.ident))
  ctx.lineWidth = 1.5
  for (let i = 0; i < idents.length; i++) {
    const kind = k[i] || "S"
    if (props.range > (SYMBOL_UP_TO[kind] || 0)) continue
    const p = F.project(la[i], lo[i])
    if (!F.onScreen(p)) continue
    const sym = S.airport[kind] || S.airport.S
    ctx.fillStyle = sym.fill; ctx.strokeStyle = sym.stroke
    ctx.beginPath()
    if (kind === "W") ctx.rect(p[0] - sym.r, p[1] - sym.r, sym.r * 2, sym.r * 2)
    else ctx.arc(p[0], p[1], sym.r, 0, 2 * Math.PI)
    ctx.fill(); ctx.stroke()
    if (!inPlan.has(idents[i])) {
      hits.push({ kind: "airport", ident: idents[i], lat: la[i], lon: lo[i], x: p[0], y: p[1] })
      if (pick && pick.kind === "airport" && pick.ident === idents[i]) F.picked = [idents[i], p[0] + sym.r + 3, p[1], S.label]
      else if (props.range <= (LABEL_UP_TO[kind] || 0)) labels.push([idents[i], p[0] + sym.r + 3, p[1]])
    }
  }
  for (const l of labels) haloText(l[0], l[1], l[2], S.label)
}

// the route: the plan's legs (route colour), the active leg in magenta from where it starts (a direct-to: from where
// it was pressed), waypoints with their idents. Legs are drawn straight between their ends: a great circle curves a
// little in this projection away from the plane, too little to see at these ranges.
function layerRoute(F) {
  const { ctx, S, cx, cy } = F
  const pick = props.pick
  const plan = props.plan, wps = arr(plan && plan.waypoints), act = plan && plan.activeIndex
  const pts = wps.map(w => F.project(w.lat, w.lon))
  for (let i = 1; i < wps.length; i++) {
    const on = act === i + 1
    ctx.strokeStyle = on ? S.dto.color : S.route.color; ctx.lineWidth = on ? S.dto.width + 1 : S.route.width
    ctx.beginPath(); ctx.moveTo(pts[i - 1][0], pts[i - 1][1]); ctx.lineTo(pts[i][0], pts[i][1]); ctx.stroke()
  }
  const direct = plan && plan.direct
  const dto = props.state && props.state.dto
  if (direct && num(direct.fromLat)) {
    const a = F.project(direct.fromLat, direct.fromLon), b = F.project(direct.lat, direct.lon)
    ctx.strokeStyle = S.dto.color; ctx.lineWidth = S.dto.width + 1
    ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke()
  } else if (!plan && dto && num(dto.dist) && num(dto.brg)) {   // (no plan message yet: from the plane)
    const p = F.at(dto.dist, dto.brg)
    ctx.strokeStyle = S.dto.color; ctx.lineWidth = S.dto.width
    ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(p[0], p[1]); ctx.stroke()
  }
  const toIdent = dto && dto.ident
  for (let i = 0; i < wps.length; i++) {
    const p = pts[i]
    if (!F.onScreen(p)) continue
    const on = wps[i].ident === toIdent
    ctx.fillStyle = on ? S.dto.color : S.route.wpt
    ctx.beginPath(); ctx.moveTo(p[0], p[1] - 6); ctx.lineTo(p[0] + 6, p[1]); ctx.lineTo(p[0], p[1] + 6); ctx.lineTo(p[0] - 6, p[1]); ctx.closePath(); ctx.fill()
    const st = { ...S.label, color: on ? S.dto.color : S.label.color }
    hits.unshift({ kind: "plan", ident: wps[i].ident, lat: wps[i].lat, lon: wps[i].lon, airport: wps[i].kind === "airport", x: p[0], y: p[1] })
    if (pick && pick.kind === "plan" && pick.ident === wps[i].ident) F.picked = [wps[i].ident, p[0] + 8, p[1] - 8, st]
    else haloText(wps[i].ident, p[0] + 8, p[1] - 8, st)
  }
  if (direct && !wps.some(w => w.ident === direct.ident)) {   // a direct-to off the plan: its target too
    const p = F.project(direct.lat, direct.lon)
    ctx.fillStyle = S.dto.color
    ctx.beginPath(); ctx.moveTo(p[0], p[1] - 7); ctx.lineTo(p[0] + 7, p[1]); ctx.lineTo(p[0], p[1] + 7); ctx.lineTo(p[0] - 7, p[1]); ctx.closePath(); ctx.fill()
  }
}

// the track vector: a dashed line from the plane along its ground track, as far as it gets in the look-ahead time at
// today's ground speed (real units: 30 s to 20 min, docs/references/map.md); none below ~5 kt (no track)
function layerTrackVector(F) {
  const f = F.f, s = props.layers.trackS
  if (!(s > 0 && num(f.track) && num(f.gs))) return
  const { ctx, S, cx, cy } = F
  const p = F.at(f.gs * s, f.track)
  ctx.strokeStyle = S.track.color; ctx.lineWidth = S.track.width; ctx.setLineDash(S.track.dash)
  ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(p[0], p[1]); ctx.stroke()
  ctx.setLineDash([])
}

// the pick: a picked lat / lon gets a cross, its coordinates as the label; the picked item's label flashes (over all)
function layerPick(F) {
  const { ctx, S } = F
  const pick = props.pick
  if (pick && pick.kind === "user") {
    const p = F.project(pick.lat, pick.lon)
    if (F.onScreen(p)) {
      ctx.strokeStyle = S.label.color; ctx.lineWidth = 2
      ctx.beginPath(); ctx.moveTo(p[0] - 6, p[1]); ctx.lineTo(p[0] + 6, p[1]); ctx.moveTo(p[0], p[1] - 6); ctx.lineTo(p[0], p[1] + 6); ctx.stroke()
      F.picked = [latLonText(pick.lat, pick.lon), p[0] + 9, p[1] - 9, S.label]
    }
  }
  if (F.picked) pickedText(F.picked[0], F.picked[1], F.picked[2], F.picked[3], S.background)
}

// the plane: nose along its heading
function layerPlane(F) {
  const { ctx, S, cx, cy, f } = F
  const hdg = num(f.heading) ? f.heading : F.rot * 180 / Math.PI
  ctx.save()
  ctx.translate(cx, cy); ctx.rotate(hdg * Math.PI / 180 - F.rot)
  ctx.fillStyle = S.plane.fill; ctx.strokeStyle = S.plane.stroke; ctx.lineWidth = 1.5
  ctx.beginPath()
  ctx.moveTo(0, -11); ctx.lineTo(2, -4); ctx.lineTo(10, 1); ctx.lineTo(10, 3); ctx.lineTo(2, 1); ctx.lineTo(1.5, 7)
  ctx.lineTo(4.5, 9.5); ctx.lineTo(4.5, 11); ctx.lineTo(0, 10); ctx.lineTo(-4.5, 11); ctx.lineTo(-4.5, 9.5); ctx.lineTo(-1.5, 7)
  ctx.lineTo(-2, 1); ctx.lineTo(-10, 3); ctx.lineTo(-10, 1); ctx.lineTo(-2, -4); ctx.closePath()
  ctx.stroke(); ctx.fill()
  ctx.restore()
}

// text over the map: orientation and the direction up (top left), range (bottom left), north pointer (top right,
// track up), what's off or missing and the base map's credit (bottom right)
function layerText(F) {
  const { ctx, S, w, h, f } = F
  const upText = props.trackUp ? (num(f.track) ? "TRK UP " + pad3(f.track) + "°" : "HDG UP " + (num(f.heading) ? pad3(f.heading) + "°" : "")) : "NORTH UP"
  haloText(upText, 8, 12, S.text)
  let sy = 28
  for (const line of groundStatus()) { haloText(line, 8, sy, { ...S.text, font: S.status.font, color: S.rings.label }); sy += 14 }
  haloText(fmtRange(props.range) + " NM", 8, h - 12, S.text)
  const dim = { ...S.text, color: S.rings.label }
  let y = h - 12
  const L = props.layers
  if (L.base !== "off") y = creditLines(F, y) - 4
  const notes = []
  if (data.value && data.value.more) notes.push("decluttered")
  for (const n of notes) { haloText(n, w - 8, y, dim, "right"); y -= 15 }
  if (props.trackUp) {
    ctx.save()
    ctx.translate(w - 18, 20); ctx.rotate(-F.rot)
    ctx.fillStyle = S.north
    ctx.beginPath(); ctx.moveTo(0, -11); ctx.lineTo(5, 3); ctx.lineTo(0, 0); ctx.lineTo(-5, 3); ctx.closePath(); ctx.fill()
    ctx.restore()
    haloText("N", w - 18, 36, { ...S.text, color: S.north }, "center")
  }
}

// The base map's credits, bottom right, upwards from y (returns the y above them): the "via" line, and under it the
// imagery's sources for the area (BeamNG.Earth's own names, full: as many as fit, then "(N more; click)"). A click on them
// (creditBox) shows every source, one a line (long ones wrapped). Each line on a black box around its text, as closed
// captions (the box half clear, the text at 75%: mapStyle.js).
// LATER: short names, if BeamNG.Earth's credits get a short form (docs/earth-api-wishlist/imagery-credits.md), so more fit
let creditsOpen = false
let creditBox = null   // where the credits were drawn: { x0, y0, x1, y1 }
function creditLines(F, y) {
  const { ctx, S, w } = F
  const src = props.layers.base === "sat" ? imageryCredits() : []
  const lines = []
  ctx.font = S.credit.font
  if (creditsOpen) {   // every source, long ones wrapped to the map's width (drawn upwards: last line first)
    for (let i = src.length - 1; i >= 0; i--) {
      const wrapped = []
      let cur = ""
      for (const word of String(src[i]).split(" ")) {
        const next = cur ? cur + " " + word : word
        if (cur && ctx.measureText(next).width > w - 16) { wrapped.push(cur); cur = word } else cur = next
      }
      if (cur) wrapped.push(cur)
      for (let j = wrapped.length - 1; j >= 0; j--) lines.push(wrapped[j])
    }
  }
  else if (src.length) {
    const max = w * 0.75
    let text = src[0], n = 1
    for (; n < src.length; n++) {
      const more = src.length - n - 1
      const next = text + "; " + src[n] + (more ? "  (" + more + " more; click)" : "")
      if (ctx.measureText(next).width > max) break
      text += "; " + src[n]
    }
    if (n < src.length) text += "  (" + (src.length - n) + " more; click)"
    lines.push(text)
  }
  lines.push(CREDITS[props.layers.base] || "")
  // each line on its own box hugging the text, as closed captions (the style: half-clear black, text at 75%)
  ctx.save()
  ctx.textAlign = "right"; ctx.textBaseline = "middle"
  let x0 = w
  const y1 = y + 7
  for (const l of lines) {
    const tw = ctx.measureText(l).width
    x0 = Math.min(x0, w - 8 - tw)
    ctx.fillStyle = S.credit.background; ctx.fillRect(Math.round(w - 11 - tw), Math.round(y - 6.5), Math.ceil(tw + 6), 13)
    ctx.fillStyle = S.credit.color; ctx.fillText(l, w - 8, y)
    y -= 13
  }
  ctx.restore()
  creditBox = src.length ? { x0: x0 - 4, y0: y + 6, x1: w, y1 } : null
  return y
}

// the base maps' credits (EOX asks for a link back); the imagery's own sources by area come from BeamNG.Earth
// (tiles.lua credits) on the line under
const CREDITS = {
  map: "Terrain Light © EOX IT Services GmbH (maps.eox.at), data © OpenStreetMap contributors",
  sat: "Imagery via BeamNG.Earth",
}

// bottom to top. A layer that's off draws nothing; new overlays slot in here.
const LAYERS = [
  { id: "ground", draw: layerGround },        // base map + terrain (layers.base, layers.terrain)
  { id: "rings", draw: layerRings },
  { id: "runways", draw: layerRunways },
  { id: "airports", draw: layerAirports },
  { id: "route", draw: layerRoute },
  { id: "trackVector", draw: layerTrackVector },   // (layers.trackS)
  { id: "pick", draw: layerPick },
  { id: "plane", draw: layerPlane },
  { id: "text", draw: layerText },
]

let perf = { n: 0, sum: 0, max: 0, logged: false }
function draw() {
  if (!ctx) return
  const t0 = performance.now()
  const S = MAP_STYLES[props.theme] || MAP_STYLES.night
  const { w, h } = fit()
  const cx = w / 2, cy = h / 2
  ctx.fillStyle = S.background; ctx.fillRect(0, 0, w, h)
  const f = fields()
  hits = []
  if (!(num(f.lat) && num(f.lon))) {
    view = null
    haloText("no position: needs BeamNG.Earth", cx, cy, S.text, "center")
    return
  }
  const dirUp = props.trackUp ? (num(f.track) ? f.track : f.heading) : 0   // the true direction pointing up
  const rot = (num(dirUp) ? dirUp : 0) * Math.PI / 180
  const pxPerM = Math.min(w, h) / 2 / (props.range * NM)
  view = { lat: f.lat, lon: f.lon, rot, pxPerM, cx, cy }
  // a point by its distance and bearing from the plane
  function at(d, brg) {
    const a = brg * Math.PI / 180 - rot
    return [cx + d * pxPerM * Math.sin(a), cy - d * pxPerM * Math.cos(a)]
  }
  function project(lat, lon) { return at(distance(f.lat, f.lon, lat, lon), bearing(f.lat, f.lon, lat, lon)) }
  const pad = 30
  function onScreen(p) { return p[0] > -pad && p[0] < w + pad && p[1] > -pad && p[1] < h + pad }
  const F = { ctx, S, f, w, h, cx, cy, rot, pxPerM, at, project, onScreen, picked: null }
  for (const L of LAYERS) {
    try { L.draw(F) } catch (e) {   // (a broken layer never takes the others down; logged once)
      if (!layerErrors.has(L.id)) { layerErrors.add(L.id); console.error("beamngFlight map layer " + L.id + ": " + e) }
    }
  }

  // how long a draw takes in software: logged once per page visit (docs/QUIRKS.md: no GPU)
  const ms = performance.now() - t0
  perf.n++; perf.sum += ms; perf.max = Math.max(perf.max, ms)
  if (perf.n === 60 && !perf.logged) {
    perf.logged = true
    const d = data.value
    console.log("beamngFlight map: " + (d ? arr(d.ident).length : 0) + " airports, draw avg " + (perf.sum / perf.n).toFixed(1) +
      " ms, max " + perf.max.toFixed(1) + " ms at " + w + "x" + h + ", range " + props.range + " nm, base " + props.layers.base +
      ", terrain " + props.layers.terrain + "; ground redraws " + gperf.n + (gperf.n ? " avg " + (gperf.sum / gperf.n).toFixed(1) +
      " ms max " + gperf.max.toFixed(1) + " ms" : ""))
    gperf = { n: 0, sum: 0, max: 0 }
  }
}
const layerErrors = new Set()

function fmtRange(r) { return r < 1 ? r.toFixed(1) : String(+r.toFixed(1)) }

let timer = null
onMounted(() => {
  ctx = canvas.value.getContext("2d")
  timer = setInterval(() => { maybeAsk(); askGround(); draw() }, 1000 / DRAW_HZ)
  maybeAsk(); draw()
})
onBeforeUnmount(() => clearInterval(timer))
watch(() => [props.range, props.trackUp, props.theme, props.layers.base, props.layers.terrain], () => { perf = { n: 0, sum: 0, max: 0, logged: false }; maybeAsk(); draw() })
</script>

<style scoped>
.bnf-mapwrap { position: relative; width: 100%; height: 100%; }
.bnf-map { display: block; width: 100%; height: 100%; cursor: crosshair; }
.readout {
  position: absolute; left: 50%; bottom: 6px; transform: translateX(-50%); white-space: nowrap; pointer-events: none;
  font: bold 12px sans-serif; padding: 2px 8px; border-radius: 3px; color: var(--bnf-text);
  background: var(--bnf-panel); border: 1px solid var(--bnf-line);
}
</style>
