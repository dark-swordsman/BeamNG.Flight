<!-- MFD page MAP: the moving map (docs/feature-specs/nav-unit.md "The map", #30). Canvas 2D, drawn in software (the
     UI has no GPU: docs/QUIRKS.md), at DRAW_HZ, not on every state message. Azimuthal equidistant around the plane
     (true distances and bearings from it; a straight line from the plane is the great circle), plane in the middle,
     `range` nm from it to the nearer edge. Track up turns the map so the ground track points up (heading below
     ~5 kt, when there's no track). Airports and runways come from GE ('BeamNGFlightMap', beamngFlight/map.lua), asked
     only when the plane has moved past a margin or the range changed. Every colour comes from MAP_STYLES. -->
<template>
  <canvas ref="canvas" class="bnf-map" />
</template>

<script setup>
import { ref, shallowRef, watch, onMounted, onBeforeUnmount } from "vue"
import { useEvents } from "@/services/events"
import { num, arr, pad3, distance, bearing, mapView } from "./common.js"
import { MAP_STYLES } from "./mapStyle.js"

const props = defineProps({
  state: { type: Object, default: null },
  range: { type: Number, default: 20 },        // nm, plane to the nearer edge
  trackUp: { type: Boolean, default: true },
  theme: { type: String, default: "night" },
  showAll: { type: Boolean, default: false },  // heliports shown (the nearest list's HELI): ask again when it changes
  plan: { type: Object, default: null },        // the flight plan ('BeamNGFlightPlan'): its legs and the active one
})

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

let perf = { n: 0, sum: 0, max: 0, logged: false }
function draw() {
  if (!ctx) return
  const t0 = performance.now()
  const S = MAP_STYLES[props.theme] || MAP_STYLES.night
  const { w, h } = fit()
  const cx = w / 2, cy = h / 2
  ctx.fillStyle = S.background; ctx.fillRect(0, 0, w, h)
  const f = fields()
  if (!(num(f.lat) && num(f.lon))) {
    haloText("no position: needs BeamNG.Earth", cx, cy, S.text, "center")
    return
  }
  const dirUp = props.trackUp ? (num(f.track) ? f.track : f.heading) : 0   // the true direction pointing up
  const rot = (num(dirUp) ? dirUp : 0) * Math.PI / 180
  const pxPerM = Math.min(w, h) / 2 / (props.range * NM)
  // a point by its distance and bearing from the plane
  function at(d, brg) {
    const a = brg * Math.PI / 180 - rot
    return [cx + d * pxPerM * Math.sin(a), cy - d * pxPerM * Math.cos(a)]
  }
  function project(lat, lon) { return at(distance(f.lat, f.lon, lat, lon), bearing(f.lat, f.lon, lat, lon)) }
  const pad = 30
  function onScreen(p) { return p[0] > -pad && p[0] < w + pad && p[1] > -pad && p[1] < h + pad }

  // range rings: half and full range
  ctx.strokeStyle = S.rings.color; ctx.lineWidth = S.rings.width; ctx.setLineDash(S.rings.dash)
  const R = props.range * NM * pxPerM
  for (const k of [0.5, 1]) { ctx.beginPath(); ctx.arc(cx, cy, R * k, 0, 2 * Math.PI); ctx.stroke() }
  ctx.setLineDash([])
  haloText(fmtRange(props.range / 2), cx + R * 0.5 * Math.SQRT1_2 + 3, cy - R * 0.5 * Math.SQRT1_2, { ...S.text, color: S.rings.label }, "left")

  const d = data.value
  if (d) {
    // runways: lines between their ends
    const rw = arr(d.rw)
    ctx.strokeStyle = S.runway.color; ctx.lineWidth = S.runway.width; ctx.lineCap = "round"
    ctx.beginPath()
    for (let i = 0; i + 3 < rw.length; i += 4) {
      const a = project(rw[i], rw[i + 1]), b = project(rw[i + 2], rw[i + 3])
      if (!onScreen(a) && !onScreen(b)) continue
      ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1])
    }
    ctx.stroke()
    // airports: symbols, then idents (so no symbol covers a label)
    const idents = arr(d.ident), la = arr(d.la), lo = arr(d.lo), k = arr(d.k)
    const labels = []
    const inPlan = new Set(arr(props.plan && props.plan.waypoints).map(w => w.ident))   // (named by the route layer)
    ctx.lineWidth = 1.5
    for (let i = 0; i < idents.length; i++) {
      const kind = k[i] || "S"
      if (props.range > (SYMBOL_UP_TO[kind] || 0)) continue
      const p = project(la[i], lo[i])
      if (!onScreen(p)) continue
      const sym = S.airport[kind] || S.airport.S
      ctx.fillStyle = sym.fill; ctx.strokeStyle = sym.stroke
      ctx.beginPath()
      if (kind === "W") ctx.rect(p[0] - sym.r, p[1] - sym.r, sym.r * 2, sym.r * 2)
      else ctx.arc(p[0], p[1], sym.r, 0, 2 * Math.PI)
      ctx.fill(); ctx.stroke()
      if (props.range <= (LABEL_UP_TO[kind] || 0) && !inPlan.has(idents[i])) labels.push([idents[i], p[0] + sym.r + 3, p[1]])
    }
    for (const l of labels) haloText(l[0], l[1], l[2], S.label)
  }

  // the route: the plan's legs (route colour), the active leg in magenta from where it starts (a direct-to: from where
  // it was pressed), waypoints with their idents. Legs are drawn straight between their ends: a great circle curves a
  // little in this projection away from the plane, too little to see at these ranges.
  const plan = props.plan, wps = arr(plan && plan.waypoints), act = plan && plan.activeIndex
  const pts = wps.map(w => project(w.lat, w.lon))
  for (let i = 1; i < wps.length; i++) {
    const on = act === i + 1
    ctx.strokeStyle = on ? S.dto.color : S.route.color; ctx.lineWidth = on ? S.dto.width + 1 : S.route.width
    ctx.beginPath(); ctx.moveTo(pts[i - 1][0], pts[i - 1][1]); ctx.lineTo(pts[i][0], pts[i][1]); ctx.stroke()
  }
  const direct = plan && plan.direct
  const dto = props.state && props.state.dto
  if (direct && num(direct.fromLat)) {
    const a = project(direct.fromLat, direct.fromLon), b = project(direct.lat, direct.lon)
    ctx.strokeStyle = S.dto.color; ctx.lineWidth = S.dto.width + 1
    ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke()
  } else if (!plan && dto && num(dto.dist) && num(dto.brg)) {   // (no plan message yet: from the plane)
    const p = at(dto.dist, dto.brg)
    ctx.strokeStyle = S.dto.color; ctx.lineWidth = S.dto.width
    ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(p[0], p[1]); ctx.stroke()
  }
  const toIdent = dto && dto.ident
  for (let i = 0; i < wps.length; i++) {
    const p = pts[i]
    if (!onScreen(p)) continue
    const on = wps[i].ident === toIdent
    ctx.fillStyle = on ? S.dto.color : S.route.wpt
    ctx.beginPath(); ctx.moveTo(p[0], p[1] - 6); ctx.lineTo(p[0] + 6, p[1]); ctx.lineTo(p[0], p[1] + 6); ctx.lineTo(p[0] - 6, p[1]); ctx.closePath(); ctx.fill()
    haloText(wps[i].ident, p[0] + 8, p[1] - 8, { ...S.label, color: on ? S.dto.color : S.label.color })
  }
  if (direct && !wps.some(w => w.ident === direct.ident)) {   // a direct-to off the plan: its target too
    const p = project(direct.lat, direct.lon)
    ctx.fillStyle = S.dto.color
    ctx.beginPath(); ctx.moveTo(p[0], p[1] - 7); ctx.lineTo(p[0] + 7, p[1]); ctx.lineTo(p[0], p[1] + 7); ctx.lineTo(p[0] - 7, p[1]); ctx.closePath(); ctx.fill()
  }

  // the plane: nose along its heading
  const hdg = num(f.heading) ? f.heading : (num(dirUp) ? dirUp : 0)
  ctx.save()
  ctx.translate(cx, cy); ctx.rotate(hdg * Math.PI / 180 - rot)
  ctx.fillStyle = S.plane.fill; ctx.strokeStyle = S.plane.stroke; ctx.lineWidth = 1.5
  ctx.beginPath()
  ctx.moveTo(0, -11); ctx.lineTo(2, -4); ctx.lineTo(10, 1); ctx.lineTo(10, 3); ctx.lineTo(2, 1); ctx.lineTo(1.5, 7)
  ctx.lineTo(4.5, 9.5); ctx.lineTo(4.5, 11); ctx.lineTo(0, 10); ctx.lineTo(-4.5, 11); ctx.lineTo(-4.5, 9.5); ctx.lineTo(-1.5, 7)
  ctx.lineTo(-2, 1); ctx.lineTo(-10, 3); ctx.lineTo(-10, 1); ctx.lineTo(-2, -4); ctx.closePath()
  ctx.stroke(); ctx.fill()
  ctx.restore()

  // overlays: orientation and the direction up (top left), range (bottom left), north pointer (top right, track up)
  const upText = props.trackUp ? (num(f.track) ? "TRK UP " + pad3(f.track) + "°" : "HDG UP " + (num(f.heading) ? pad3(f.heading) + "°" : "")) : "NORTH UP"
  haloText(upText, 8, 12, S.text)
  haloText(fmtRange(props.range) + " NM", 8, h - 12, S.text)
  if (d && d.more) haloText("decluttered", w - 8, h - 12, { ...S.text, color: S.rings.label }, "right")
  if (props.trackUp) {
    ctx.save()
    ctx.translate(w - 18, 20); ctx.rotate(-rot)
    ctx.fillStyle = S.north
    ctx.beginPath(); ctx.moveTo(0, -11); ctx.lineTo(5, 3); ctx.lineTo(0, 0); ctx.lineTo(-5, 3); ctx.closePath(); ctx.fill()
    ctx.restore()
    haloText("N", w - 18, 36, { ...S.text, color: S.north }, "center")
  }

  // how long a draw takes in software: logged once per page visit (docs/QUIRKS.md: no GPU)
  const ms = performance.now() - t0
  perf.n++; perf.sum += ms; perf.max = Math.max(perf.max, ms)
  if (perf.n === 60 && !perf.logged) {
    perf.logged = true
    console.log("beamngFlight map: " + (d ? arr(d.ident).length : 0) + " airports, draw avg " + (perf.sum / perf.n).toFixed(1) +
      " ms, max " + perf.max.toFixed(1) + " ms at " + w + "x" + h + ", range " + props.range + " nm")
  }
}

function fmtRange(r) { return r < 1 ? r.toFixed(1) : String(+r.toFixed(1)) }

let timer = null
onMounted(() => {
  ctx = canvas.value.getContext("2d")
  timer = setInterval(() => { maybeAsk(); draw() }, 1000 / DRAW_HZ)
  maybeAsk(); draw()
})
onBeforeUnmount(() => clearInterval(timer))
watch(() => [props.range, props.trackUp, props.theme], () => { perf = { n: 0, sum: 0, max: 0, logged: false }; maybeAsk(); draw() })
</script>

<style scoped>
.bnf-map { display: block; width: 100%; height: 100%; }
</style>
