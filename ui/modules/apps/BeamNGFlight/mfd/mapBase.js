// The MFD map's ground (#32): the base map (topographic or satellite tiles) and the terrain shading, drawn together
// into a north-up picture larger than the view (the "ground canvas"), redrawn only when something changed (the plane
// moved a few percent of the range, new tiles, new terrain, the altitude); every frame map.vue only turns and shifts
// that one picture (the UI draws in software: docs/QUIRKS.md).
//
// Tiles: slippy-map (web mercator) z / x / y from BeamNG.Earth, as files its server writes on request
// (lua/ge/extensions/beamngFlight/tiles.lua). Each tile is drawn onto our azimuthal map by an affine transform from its
// corners, in pieces at low zoom (where a tile spans hundreds of km and the two projections drift apart). While a
// tile is missing, the nearest loaded coarser tile stands in for it. A theme's colour filter (night: the topographic
// map inverted, the imagery dimmed) is applied once per tile when it loads, not every draw.
// Terrain: ground elevations on a grid (lua/ge/extensions/beamngFlight/terrain.lua), coloured by height relative to the
// plane as real units' relative terrain: red above the plane or less than 100 ft below, yellow 100 to 1000 ft below,
// nothing lower (docs/references/map.md).
import { destination } from "../shared/common.js"
import { useBridge } from "@/bridge"

const MAX_Z = 18          // BeamNG.Earth's server: maptiles.MAX_Z
const MAX_TILES = 64      // tiles a ground canvas at most (a bigger set means a zoom error: skipped)
const MAX_IMAGES = 300    // tile images kept (then the least recently used go)
const ASK_MAX = 128       // tiles a request at most (tiles.lua)
const RED_FT = 100, YELLOW_FT = 1000
const FT = 0.3048

// ---- slippy-map tile math ---------------------------------------------------------------------------------------
function tileLon(x, z) { return x / 2 ** z * 360 - 180 }
function tileLat(y, z) { const n = Math.PI * (1 - 2 * y / 2 ** z); return Math.atan(Math.sinh(n)) * 180 / Math.PI }
function lonTile(lon, z) { return (lon + 180) / 360 * 2 ** z }
function latTile(lat, z) {
  const r = Math.max(-85.05, Math.min(85.05, lat)) * Math.PI / 180
  return (1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2 * 2 ** z
}
// the zoom whose tile pixels are closest to the map's pixels (256 px tiles)
export function zoomFor(lat, pxPerM) {
  const z = Math.round(Math.log2(156543.03 * Math.cos(lat * Math.PI / 180) * pxPerM))
  return Math.max(1, Math.min(MAX_Z, z))
}

// ---- the tiles: which are there (from Lua), their images ---------------------------------------------------------
const ready = new Map()     // "layer/z/x/y" -> { path, prov }
const images = new Map()    // path -> { img, ok, used, filtered: Map(filter -> canvas) }
let tileError = null        // tiles.lua's reason when it can't get tiles
let credits = []            // the imagery's sources for the area shown (tiles.lua credits), full names
export function imageryCredits() { return credits }
let onLoaded = () => {}
export function onTileLoaded(fn) { onLoaded = fn }
export function tilesError() { return tileError }

// Lua's 'BeamNGFlightTiles': the tiles that are there
export function tilesAnswer(d) {
  if (d && d.credits !== undefined) { credits = Array.isArray(d.credits) ? d.credits : Object.values(d.credits || {}); return }
  tileError = d && d.error ? d.error : null
  for (const t of (d && Array.isArray(d.tiles) ? d.tiles : Object.values((d && d.tiles) || {}))) {
    const was = ready.get(t.key)
    if (!was || was.path !== t.path) ready.set(t.key, { path: t.path, prov: !!t.prov })
  }
}

// ask Lua for the missing tiles (the most wanted first)
export function askTiles(missing) {
  const list = JSON.stringify(missing.slice(0, ASK_MAX))
  useBridge().api.engineLua("if beamngFlight_core then beamngFlight_core.tiles(" + JSON.stringify(list) + ") end")
}

// ask Lua for the imagery's credits over the lat / lon box b
export function askCredits(b) {
  useBridge().api.engineLua("if beamngFlight_core then beamngFlight_core.tileCredits(" + [b.s, b.w, b.n, b.e].map(Number).join(", ") + ") end")
}

// a tile's image with the filter applied, or null (not there, or still loading: loading starts here)
function image(key, filter) {
  const r = ready.get(key)
  if (!r) return null
  let e = images.get(r.path)
  if (!e) {
    if (images.size >= MAX_IMAGES) {   // (the least recently used goes)
      let old = null
      for (const [p, v] of images) if (!old || v.used < old[1].used) old = [p, v]
      images.delete(old[0])
    }
    e = { img: new Image(), ok: false, used: 0, filtered: new Map() }
    e.img.onload = () => { e.ok = true; onLoaded() }
    e.img.onerror = () => { e.bad = true }
    e.img.src = r.path
    images.set(r.path, e)
  }
  e.used = performance.now()
  if (!e.ok) return null
  if (!filter) return e.img
  let c = e.filtered.get(filter)
  if (!c) {
    c = document.createElement("canvas")
    c.width = e.img.naturalWidth; c.height = e.img.naturalHeight
    const g = c.getContext("2d")
    g.filter = filter
    g.drawImage(e.img, 0, 0)
    e.filtered.set(filter, c)
  }
  return c
}

// Draw the part (sx, sy, size: source pixels) of image img over tile (z, x, y)'s footprint, in n x n pieces: each
// piece an affine map from its corners (project: lat / lon -> ground canvas px).
function drawTile(g, img, sx, sy, size, z, x, y, project) {
  const n = z <= 6 ? 4 : z <= 9 ? 2 : 1
  const step = size / n
  for (let i = 0; i < n; i++) {
    for (let j = 0; j < n; j++) {
      const u0 = x + i / n, u1 = x + (i + 1) / n, v0 = y + j / n, v1 = y + (j + 1) / n
      const tl = project(tileLat(v0, z), tileLon(u0, z))
      const tr = project(tileLat(v0, z), tileLon(u1, z))
      const bl = project(tileLat(v1, z), tileLon(u0, z))
      const w = Math.hypot(tr[0] - tl[0], tr[1] - tl[1])
      if (!(w > 0.01)) continue
      // (each piece reaches ~1 px past all four edges: its anti-aliased edge falls under the next piece, no seams
      // even where low-zoom tiles land skewed)
      const ex = 1 / w, ey = 1 / Math.max(0.01, Math.hypot(bl[0] - tl[0], bl[1] - tl[1]))
      g.save()
      g.transform(tr[0] - tl[0], tr[1] - tl[1], bl[0] - tl[0], bl[1] - tl[1], tl[0], tl[1])
      g.drawImage(img, sx + i * step, sy + j * step, step, step, -ex, -ey, 1 + 2 * ex, 1 + 2 * ey)
      g.restore()
    }
  }
}

// The base map into the ground canvas g: layer 'map' / 'sat', zoom z, over the lat / lon box b ({ s, n, w, e }).
// Returns { missing: the tiles still to come, nearest the middle first (for askTiles), total, shown (drawn from their
// own file, a stand-in counts) }.
export function drawBaseTiles(g, layer, z, b, project, filter) {
  const x0 = Math.floor(lonTile(b.w, z)), x1 = Math.floor(lonTile(b.e, z))
  const y0 = Math.floor(latTile(b.n, z)), y1 = Math.floor(latTile(b.s, z))
  // LATER: a view across the 180th meridian (x wraps): today its far side stays blank
  const total = (x1 - x0 + 1) * (y1 - y0 + 1)
  if (total > MAX_TILES) return { missing: [], total: 0, shown: 0 }
  const missing = []
  let shown = 0
  const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
  for (let x = x0; x <= x1; x++) {
    for (let y = y0; y <= y1; y++) {
      const key = layer + "/" + z + "/" + x + "/" + y
      const r = ready.get(key)
      if (!r || r.prov) missing.push([(x - cx) ** 2 + (y - cy) ** 2, [z, x, y, layer]])
      const img = image(key, filter)
      if (img) { drawTile(g, img, 0, 0, img.width, z, x, y, project); shown++; continue }
      // a coarser tile that's there stands in (up to 4 levels up): the part of it over this tile
      for (let k = 1; k <= 4 && z - k >= 0; k++) {
        const pz = z - k, px = x >> k, py = y >> k
        const pimg = image(layer + "/" + pz + "/" + px + "/" + py, filter)
        if (!pimg) continue
        const size = pimg.width / 2 ** k
        drawTile(g, pimg, (x - (px << k)) * size, (y - (py << k)) * size, size, z, x, y, project)
        break
      }
    }
  }
  return { missing: missing.sort((a, b) => a[0] - b[0]).map(m => m[1]), total, shown }
}

// ---- terrain ------------------------------------------------------------------------------------------------------
// Terrain shading into the ground canvas g from Lua's 'BeamNGFlightTerrain' t, relative to altitude alt (m): each grid
// point's cell (half a step each way) filled red or yellow. Returns { known, total, red, yellow }: points, red and
// yellow only those within `seen` px of the canvas point (cx, cy), the part of the grid on screen (the grid reaches
// past the view's corners, so shading off screen would hide "nothing near" from the status).
export function drawTerrain(g, t, alt, project, style, cx, cy, seen) {
  const n = { known: 0, total: t.nx * t.ny, red: 0, yellow: 0 }
  const h = Array.isArray(t.h) ? t.h : Object.values(t.h || {})
  const hl = t.dLat / 2, hw = t.dLon / 2
  for (const [cls, color] of [["red", style.red], ["yellow", style.yellow]]) {
    g.fillStyle = color
    g.beginPath()
    for (let r = 0; r < t.ny; r++) {
      for (let c = 0; c < t.nx; c++) {
        const e = h[r * t.nx + c]
        if (!(e > -99999)) continue
        const below = (alt - e) / FT
        const is = below < RED_FT ? "red" : below < YELLOW_FT ? "yellow" : null
        if (cls === "red") n.known++
        if (is !== cls) continue
        const la = t.lat0 + r * t.dLat, lo = t.lon0 + c * t.dLon
        const m = project(la, lo)
        if (Math.hypot(m[0] - cx, m[1] - cy) <= seen) n[is]++
        const a = project(la - hl, lo - hw), b = project(la - hl, lo + hw), d = project(la + hl, lo + hw), q = project(la + hl, lo - hw)
        g.moveTo(a[0], a[1]); g.lineTo(b[0], b[1]); g.lineTo(d[0], d[1]); g.lineTo(q[0], q[1]); g.closePath()
      }
    }
    g.fill()
  }
  return n
}

// the lat / lon box of a square of half-size m metres around lat / lon (its corners and edge middles)
export function boxAround(lat, lon, m) {
  let s = 90, n = -90, w = 180, e = -180
  for (let k = 0; k < 8; k++) {
    const p = destination(lat, lon, m * (k % 2 ? Math.SQRT2 : 1), k * 45)
    s = Math.min(s, p[0]); n = Math.max(n, p[0]); w = Math.min(w, p[1]); e = Math.max(e, p[1])
  }
  return { s, n, w, e }
}
