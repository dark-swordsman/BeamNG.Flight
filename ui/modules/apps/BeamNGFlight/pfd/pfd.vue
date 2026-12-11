<!-- The PFD: a canvas drawing the flight state (fields in SI units and degrees, see lua/ge/extensions/beamngFlight/fields.lua),
     redrawn on every state message. Drawn in a fixed 500 x 360 logical space, scaled to fit the canvas. -->
<template>
  <canvas ref="canvas" class="bnf-pfd" />
</template>

<script setup>
import { ref, watch, onMounted } from "vue"
import { BUILD, SETTINGS, KT, FT, FPM, num, arr, wrap360, pad3, nm, eta } from "../shared/common.js"

const props = defineProps({ state: { type: Object, default: null } })

const W = 500, H = 360

// layout (logical px)
const ATT = { x: 95, y: 30, w: 290, h: 250 }          // attitude
const CX = ATT.x + ATT.w / 2, CY = ATT.y + ATT.h / 2
const SPD = { x: 22, y: 40, w: 62, h: 230 }           // speed tape
const ALT = { x: 396, y: 40, w: 66, h: 230 }          // altitude tape
const VSI = { x: 468, y: 60, w: 26, h: 190 }          // vertical speed
const HDG = { x: 95, y: 288, w: 290, h: 34 }          // heading tape
const PX_PER_DEG = 4                                  // pitch scale
const BANK_R = 112

const C = {
  sky: "#2f6fb4", ground: "#7a5230", line: "#ffffff", tape: "rgba(20,24,30,0.78)", text: "#eef1f4",
  box: "#000000", sym: "#ffd400", dim: "rgba(238,241,244,0.6)", bad: "#f44336", dto: "#e040fb",
  ok: "#4caf50", inactive: "#ffb300", error: "#f44336", bug: "#00e5ff", mode: "#4caf50",
  earth: "#7a5230",
}

const canvas = ref(null)
let ctx = null

function fit() {
  const el = canvas.value
  const dpr = window.devicePixelRatio || 1
  const cw = Math.max(1, Math.round(el.clientWidth * dpr)), ch = Math.max(1, Math.round(el.clientHeight * dpr))
  if (el.width !== cw || el.height !== ch) { el.width = cw; el.height = ch }
  const s = Math.min(cw / W, ch / H)
  ctx.setTransform(s, 0, 0, s, (cw - W * s) / 2, (ch - H * s) / 2)
}

function text(str, x, y, size, color, align, base) {
  ctx.font = "bold " + size + "px sans-serif"
  ctx.fillStyle = color || C.text
  ctx.textAlign = align || "center"
  ctx.textBaseline = base || "middle"
  ctx.fillText(str, x, y)
}

function cross(r) {   // a failed instrument
  ctx.strokeStyle = C.bad; ctx.lineWidth = 3
  ctx.beginPath(); ctx.moveTo(r.x, r.y); ctx.lineTo(r.x + r.w, r.y + r.h)
  ctx.moveTo(r.x + r.w, r.y); ctx.lineTo(r.x, r.y + r.h); ctx.stroke()
}

function readout(x, y, w, h, str, align) {
  ctx.fillStyle = C.box; ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
  ctx.fillRect(x, y - h / 2, w, h); ctx.strokeRect(x, y - h / 2, w, h)
  text(str, align === "left" ? x + 5 : x + w / 2, y, 17, C.text, align === "left" ? "left" : "center")
}

// ---- attitude ------------------------------------------------------------------------------
function attitude(f) {
  const pitch = f.pitch, roll = f.roll
  ctx.save()
  ctx.beginPath(); ctx.rect(ATT.x, ATT.y, ATT.w, ATT.h); ctx.clip()
  if (!num(pitch) || !num(roll)) {
    ctx.fillStyle = "#1b1f26"; ctx.fillRect(ATT.x, ATT.y, ATT.w, ATT.h)
    ctx.restore(); cross(ATT); return
  }
  ctx.translate(CX, CY)
  ctx.rotate(-roll * Math.PI / 180)
  ctx.save()
  ctx.translate(0, pitch * PX_PER_DEG)
  ctx.fillStyle = C.sky; ctx.fillRect(-600, -1200, 1200, 1200)
  ctx.fillStyle = C.ground; ctx.fillRect(-600, 0, 1200, 1200)
  ctx.strokeStyle = C.line; ctx.lineWidth = 2
  ctx.beginPath(); ctx.moveTo(-600, 0); ctx.lineTo(600, 0); ctx.stroke()
  // pitch ladder, around the current pitch only
  ctx.lineWidth = 1.5
  const lo = Math.ceil((pitch - 35) / 5) * 5, hi = Math.floor((pitch + 35) / 5) * 5
  for (let p = lo; p <= hi; p += 5) {
    if (p === 0 || p < -90 || p > 90) continue
    const y = -p * PX_PER_DEG, half = p % 10 === 0 ? 40 : 18
    ctx.beginPath(); ctx.moveTo(-half, y); ctx.lineTo(half, y); ctx.stroke()
    if (p % 10 === 0) {
      text(String(Math.abs(p)), -half - 14, y, 12, C.line)
      text(String(Math.abs(p)), half + 14, y, 12, C.line)
    }
  }
  ctx.restore()
  // sky pointer: turns with the horizon, points up into the sky
  ctx.fillStyle = C.line
  ctx.beginPath(); ctx.moveTo(0, -BANK_R + 2); ctx.lineTo(-8, -BANK_R + 15); ctx.lineTo(8, -BANK_R + 15); ctx.closePath(); ctx.fill()
  // slip: the bar under the pointer moves sideways with sideslip
  if (num(f.slip)) {
    const sx = Math.max(-14, Math.min(14, f.slip * 2))
    ctx.fillRect(-9 + sx, -BANK_R + 18, 18, 4)
  }
  ctx.restore()

  // fixed bank scale
  ctx.save()
  ctx.translate(CX, CY)
  ctx.strokeStyle = C.line; ctx.lineWidth = 2
  ctx.beginPath(); ctx.arc(0, 0, BANK_R, (-90 - 60) * Math.PI / 180, (-90 + 60) * Math.PI / 180); ctx.stroke()
  for (const a of [-60, -45, -30, -20, -10, 10, 20, 30, 45, 60]) {
    const r = a * Math.PI / 180, len = Math.abs(a) % 30 === 0 ? 12 : 7
    ctx.beginPath()
    ctx.moveTo(Math.sin(r) * BANK_R, -Math.cos(r) * BANK_R)
    ctx.lineTo(Math.sin(r) * (BANK_R + len), -Math.cos(r) * (BANK_R + len))
    ctx.stroke()
  }
  ctx.fillStyle = C.sym   // zero index
  ctx.beginPath(); ctx.moveTo(0, -BANK_R - 1); ctx.lineTo(-7, -BANK_R - 12); ctx.lineTo(7, -BANK_R - 12); ctx.closePath(); ctx.fill()
  // aircraft symbol
  ctx.strokeStyle = "#000"; ctx.lineWidth = 1; ctx.fillStyle = C.sym
  for (const seg of [[-75, -30], [30, 75]]) {
    ctx.fillRect(seg[0], -3, seg[1] - seg[0], 6); ctx.strokeRect(seg[0], -3, seg[1] - seg[0], 6)
  }
  ctx.fillRect(-4, -4, 8, 8); ctx.strokeRect(-4, -4, 8, 8)
  ctx.restore()
  ctx.restore()
}

// ---- tapes ---------------------------------------------------------------------------------
// a vertical tape: value v at the middle, pxPer px per unit, a tick every `minor`, a label every `major`
function vtape(r, v, pxPer, minor, major, side, label) {
  ctx.save()
  ctx.fillStyle = C.tape; ctx.fillRect(r.x, r.y, r.w, r.h)
  ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip()
  if (num(v)) {
    const mid = r.y + r.h / 2, span = r.h / 2 / pxPer
    ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
    for (let t = Math.ceil((v - span) / minor) * minor; t <= v + span; t += minor) {
      const y = mid - (t - v) * pxPer, isMajor = Math.round(t) % major === 0, len = isMajor ? 12 : 6
      const x0 = side === "left" ? r.x + r.w - len : r.x
      ctx.beginPath(); ctx.moveTo(x0, y); ctx.lineTo(x0 + len, y); ctx.stroke()
      if (isMajor) text(label(t), side === "left" ? r.x + r.w - 16 : r.x + 16, y, 12, C.text, side === "left" ? "right" : "left")
    }
  }
  ctx.restore()
  if (!num(v)) cross(r)
}

function speed(f, ap) {
  const kt = num(f.ias) ? f.ias * KT : null
  vtape(SPD, kt, 3, 5, 10, "left", t => t < 0 ? "" : String(t))
  readout(SPD.x - 4, SPD.y + SPD.h / 2, SPD.w + 4, 26, kt === null ? "---" : String(Math.max(0, Math.round(kt))))
  if (ap && num(ap.spd) && kt !== null) {   // the speed bug, on the tape's inner edge (pinned to the ends), over the readout
    const by = SPD.y + SPD.h / 2 - (ap.spd * KT - kt) * 3
    bugMark(SPD.x + SPD.w, Math.max(SPD.y + 7, Math.min(SPD.y + SPD.h - 7, by)), -1)
  }
  text("IAS kt", SPD.x + SPD.w / 2, SPD.y - 10, 11, C.dim)
  text("GS " + (num(f.gs) ? Math.round(f.gs * KT) : "---"), SPD.x + SPD.w / 2, SPD.y + SPD.h + 12, 12, C.text)
}

// a bug: a cyan notch on a tape's inner edge (the callers pin it to the ends when off the tape)
function bugMark(x, y, dir) {   // dir: +1 points right, -1 left, 0 points down (heading tape)
  ctx.fillStyle = C.bug
  ctx.beginPath()
  if (dir === 0) { ctx.moveTo(x - 7, y); ctx.lineTo(x + 7, y); ctx.lineTo(x + 7, y + 6); ctx.lineTo(x, y + 2); ctx.lineTo(x - 7, y + 6) }
  else { ctx.moveTo(x, y - 7); ctx.lineTo(x, y + 7); ctx.lineTo(x + 6 * dir, y + 7); ctx.lineTo(x + 2 * dir, y); ctx.lineTo(x + 6 * dir, y - 7) }
  ctx.closePath(); ctx.fill()
}

function altitude(f, from, ap) {
  const ft = num(f.alt) ? f.alt * FT : null
  vtape(ALT, ft, 0.25, 100, 100, "right", t => t % 200 === 0 ? String(t) : "")
  if (ft !== null && from.alt === "earth" && num(f.ra)) groundBand(ft, ft - f.ra * FT)
  readout(ALT.x, ALT.y + ALT.h / 2, ALT.w + 4, 26, ft === null ? "-----" : String(Math.round(ft)))
  if (ap && num(ap.alt) && ft !== null) {   // the altitude bug, over the readout so it shows when on the value
    const by = ALT.y + ALT.h / 2 - (ap.alt * FT - ft) * 0.25
    bugMark(ALT.x, Math.max(ALT.y + 7, Math.min(ALT.y + ALT.h - 7, by)), 1)
    text(String(Math.round(ap.alt * FT)), ALT.x + ALT.w / 2, ALT.y - 10, 13, C.bug)
  } else text("ALT ft", ALT.x + ALT.w / 2, ALT.y - 10, 11, C.dim)
  if (from.alt && from.alt !== "earth") text("(" + from.alt + ")", ALT.x + ALT.w / 2, ALT.y + ALT.h + 12, 11, C.inactive)
}

// the ground on the altitude tape: a hatched brown band from the ground's altitude (where the radar altitude is 0)
// down, once it's in view (on this scale below ~460 ft)
function groundBand(ft, groundFt) {
  const y = ALT.y + ALT.h / 2 - (groundFt - ft) * 0.25
  if (y >= ALT.y + ALT.h) return
  const top = Math.max(ALT.y, y)
  ctx.save()
  ctx.beginPath(); ctx.rect(ALT.x, top, ALT.w, ALT.y + ALT.h - top); ctx.clip()
  ctx.fillStyle = C.earth; ctx.globalAlpha = 0.85; ctx.fillRect(ALT.x, top, ALT.w, ALT.y + ALT.h - top)
  ctx.globalAlpha = 1; ctx.strokeStyle = "rgba(0,0,0,0.45)"; ctx.lineWidth = 2
  for (let d = -ALT.h; d < ALT.w + ALT.h; d += 9) {
    ctx.beginPath(); ctx.moveTo(ALT.x + d, y); ctx.lineTo(ALT.x + d - ALT.h, y + ALT.h); ctx.stroke()
  }
  ctx.strokeStyle = C.line; ctx.lineWidth = 2
  ctx.beginPath(); ctx.moveTo(ALT.x, y); ctx.lineTo(ALT.x + ALT.w, y); ctx.stroke()
  ctx.restore()
}

// the radar altitude, low right in the attitude area beside the altitude tape, shown below SETTINGS.raMaxFt (as
// real units: blank above), with a little hysteresis so it doesn't flicker at the limit. Finer steps near the ground.
// The label is amber while this plane has no zero (SYS page): it then reads from a point inside the plane, a few
// feet high on the ground.
const RA_HYST_FT = 50
let raShown = false
const RA_HINT_M = 10, RA_HINT_GS = 0.5   // as core.lua's RA_ZERO_MAX_M / RA_ZERO_MAX_SPEED
function radarAlt(f, zeroed, isPlane) {
  if (!num(f.ra)) { raShown = false; return }
  const ft = f.ra * FT
  raShown = ft < SETTINGS.raMaxFt + (raShown ? RA_HYST_FT : 0)
  if (!raShown) return
  const step = ft > 200 ? 10 : ft > 50 ? 5 : 1
  const w = 72, h = 22, x = ATT.x + ATT.w - w - 4, y = ATT.y + ATT.h - 16
  ctx.fillStyle = "rgba(0,0,0,0.6)"; ctx.fillRect(x, y - h / 2, w, h)
  text("RA", x + 5, y, 11, zeroed ? C.dim : C.inactive, "left")
  text(String(Math.round(ft / step) * step), x + w - 5, y, 16, C.text, "right")
  // not zeroed, on the ground and stopped (where ZERO RA works: core.lua RA_ZERO_MAX_M): say how, once it can be done
  // (#66); gone once zeroed. (The amber "RA" alone didn't tell a new pilot what was wrong.)
  // Planes only: a vehicle that isn't one already has the red X and its own message.
  if (isPlane && !zeroed && f.ra < RA_HINT_M && !(f.gs > RA_HINT_GS)) {
    const str = "ZERO RA: MFD SYS", hy = y - h / 2 - 9
    ctx.font = "bold 11px sans-serif"
    const tw = ctx.measureText(str).width + 10
    ctx.fillStyle = "rgba(0,0,0,0.6)"; ctx.fillRect(x + w - tw, hy - 8, tw, 16)
    text(str, x + w - 5, hy, 11, C.inactive, "right")
  }
}

// non-linear: 60 % of the half-height reaches 1000 ft/min, the rest up to 3000
function vsPx(fpm) {
  const half = VSI.h / 2, a = Math.abs(fpm)
  const px = a <= 1000 ? a / 1000 * half * 0.6 : half * 0.6 + Math.min(1, (a - 1000) / 2000) * half * 0.4
  return fpm < 0 ? -px : px
}

function vsi(f, ap) {
  const r = VSI, mid = r.y + r.h / 2
  ctx.fillStyle = C.tape; ctx.fillRect(r.x, r.y, r.w, r.h)
  ctx.strokeStyle = C.dim; ctx.lineWidth = 1
  for (const m of [-2000, -1000, -500, 500, 1000, 2000]) {
    const y = mid - vsPx(m); ctx.beginPath(); ctx.moveTo(r.x, y); ctx.lineTo(r.x + 6, y); ctx.stroke()
  }
  ctx.beginPath(); ctx.moveTo(r.x, mid); ctx.lineTo(r.x + r.w, mid); ctx.stroke()
  if (!num(f.vs)) { cross(r); return }
  if (ap && ap.engaged && ap.vert === "VS" && num(ap.vs)) bugMark(r.x + r.w, mid - vsPx(ap.vs * FPM), -1)
  const fpm = f.vs * FPM
  ctx.fillStyle = C.text
  const h = vsPx(fpm)
  ctx.fillRect(r.x + 9, h > 0 ? mid - h : mid, 8, Math.abs(h))
  text((fpm > 0 ? "+" : "") + Math.round(fpm / 10) * 10, r.x + r.w / 2, fpm >= 0 ? r.y - 10 : r.y + r.h + 10, 11, C.text)
}

function heading(f, from, ap, dto) {
  const r = HDG, h = f.heading
  ctx.save()
  ctx.fillStyle = C.tape; ctx.fillRect(r.x, r.y, r.w, r.h)
  ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip()
  if (num(h)) {
    const pxPer = 3, span = r.w / 2 / pxPer, mid = r.x + r.w / 2
    ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
    for (let t = Math.ceil((h - span) / 5) * 5; t <= h + span; t += 5) {
      const x = mid + (t - h) * pxPer, major = wrap360(t) % 10 === 0
      ctx.beginPath(); ctx.moveTo(x, r.y); ctx.lineTo(x, r.y + (major ? 10 : 5)); ctx.stroke()
      if (major) {
        const d = wrap360(t), lbl = { 0: "N", 90: "E", 180: "S", 270: "W" }[d]
        text(lbl || pad3(d), x, r.y + 22, 12, lbl ? C.sym : C.text)
      }
    }
  }
  ctx.restore()
  if (!num(h)) { cross(r); return }
  if (ap && num(ap.hdg)) {
    const off = ((ap.hdg - h + 540) % 360 - 180) * 3
    bugMark(r.x + r.w / 2 + Math.max(-r.w / 2 + 7, Math.min(r.w / 2 - 7, off)), r.y, 0)
  }
  const nav = props.state && props.state.nav
  if (nav && num(nav.dtk)) {   // the desired track: a magenta line across the tape's lower half
    const toff = ((nav.dtk - h + 540) % 360 - 180) * 3
    if (Math.abs(toff) < r.w / 2) {
      ctx.strokeStyle = C.dto; ctx.lineWidth = 2.5
      ctx.beginPath(); ctx.moveTo(r.x + r.w / 2 + toff, r.y + 12); ctx.lineTo(r.x + r.w / 2 + toff, r.y + r.h); ctx.stroke()
    }
  }
  if (dto && num(dto.brg)) {   // the direct-to bearing: a magenta diamond (pinned to the ends when off the tape)
    const doff = ((dto.brg - h + 540) % 360 - 180) * 3
    const dx = r.x + r.w / 2 + Math.max(-r.w / 2 + 6, Math.min(r.w / 2 - 6, doff))
    ctx.fillStyle = C.dto
    ctx.beginPath(); ctx.moveTo(dx, r.y + r.h - 12); ctx.lineTo(dx + 6, r.y + r.h - 6); ctx.lineTo(dx, r.y + r.h); ctx.lineTo(dx - 6, r.y + r.h - 6); ctx.closePath(); ctx.fill()
  }
  readout(CX - 28, r.y - 2, 56, 22, pad3(h) + "°")
  text(from.heading === "earth" ? "TRUE" : "WORLD", r.x + r.w + 6, r.y + r.h / 2, 11,
    from.heading === "earth" ? C.dim : C.inactive, "left")
}

// the active leg under the heading tape: waypoint, desired track, distance, ETE (navigator: state.nav)
function dtoLine(nav, dto) {
  if (nav && num(nav.dtk)) {
    const str = (nav.direct ? "DTO " : "") + nav.to + "  DTK " + pad3(nav.dtk) + "°  " + nm(nav.dis) + " nm  " + eta(nav.ete) +
      (nav.ended ? "  END" : "")
    text(str, CX, HDG.y + HDG.h + 11, 12, C.dto)
  } else if (dto) {
    text((dto.ident || "") + "  no position", CX, HDG.y + HDG.h + 11, 12, C.dto)
  }
}

// the course deviation indicator: a lateral deviation scale low in the attitude area (two dots each side, full
// scale = the navigator's CDI scale, ENR 2 nm / TERM 1 nm) and a magenta bar where the course is; pinned to the end
// when off scale
const CDI = { y: ATT.y + ATT.h - 16, dot: 26 }
function cdi(nav) {
  if (!(nav && num(nav.xtk) && num(nav.cdiScale))) return
  const y = CDI.y
  ctx.fillStyle = "rgba(0,0,0,0.45)"; ctx.fillRect(CX - CDI.dot * 2 - 14, y - 9, CDI.dot * 4 + 28, 18)
  ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
  for (const k of [-2, -1, 1, 2]) { ctx.beginPath(); ctx.arc(CX + k * CDI.dot, y, 3.5, 0, 2 * Math.PI); ctx.stroke() }
  ctx.beginPath(); ctx.moveTo(CX, y - 7); ctx.lineTo(CX, y + 7); ctx.stroke()
  // plane right of the course (xtk > 0): the course is left of us
  const dev = Math.max(-1, Math.min(1, -nav.xtk / nav.cdiScale)) * CDI.dot * 2
  ctx.fillStyle = C.dto
  ctx.beginPath(); ctx.moveTo(CX + dev, y - 7); ctx.lineTo(CX + dev + 5, y); ctx.lineTo(CX + dev, y + 7); ctx.lineTo(CX + dev - 5, y); ctx.closePath(); ctx.fill()
  text(nav.cdiName || "", CX - CDI.dot * 2 - 20, y, 10, C.dto, "right")
}

function corners(f) {
  text("AoA " + (num(f.aoa) ? f.aoa.toFixed(1) + "°" : "---"), SPD.x - 4, 14, 13, C.text, "left")
  text("G " + (num(f.g) ? f.g.toFixed(1) : "---"), W - 6, 14, 13, C.text, "right")
}

// The autopilot's mode line, top centre, in fixed columns (AP, lateral, vertical) so nothing moves as modes change.
// Active modes in green; armed modes (waiting to take over by themselves: NAV, ALTS, ALT) in a smaller white row
// under their column. A mode that just went from armed to active flashes for 10 s (flashLat / flashVert), as real
// units do. Right of them the auto-throttle, which works with the AP off too: SPD and its bug, THR CLB / THR IDLE
// while FLC drives the throttle, or the amber SPD OFF caution after it disconnects (autopilot.lua). YD (the yaw damper,
// on with the AP or alone) shows green beside AP in the AP column; after it turns off, an amber YD flashes for 5 s
// (ydAlert), as the G1000 guide's status box does.
const MODE_COLS = [CX - 92, CX - 22, CX + 66]   // column centres
function modes(ap) {
  if (!ap) return
  const y = 14, yArmed = 31
  if (ap.thr) text("THR " + ap.thr, CX + 150, y, 13, C.mode)
  else if (ap.at && num(ap.spd)) text("SPD " + Math.round(ap.spd * KT), CX + 150, y, 13, C.mode)
  else if (ap.atAlert) text("SPD OFF", CX + 150, y, 13, C.inactive)
  const blinkOff = Math.floor(Date.now() / 500) % 2 === 1   // (redrawn with every state update, many times a second)
  const apOn = ap.engaged || ap.pending
  if (ap.yd) text("YD", MODE_COLS[0] + (apOn ? 13 : 0), y, 13, C.mode)
  else if (ap.ydAlert && !blinkOff) text("YD", MODE_COLS[0] + (apOn ? 13 : 0), y, 13, C.inactive)
  if (!apOn) { text("AP OFF", CX, y, 13, C.dim); return }
  const vert = ap.vert === "ALT" ? "ALT " + (num(ap.altHold) ? Math.round(ap.altHold * FT) : "")
    : ap.vert === "ALTS" ? "ALTS " + (num(ap.alt) ? Math.round(ap.alt * FT) : "")
    : ap.vert === "VS" ? "VS " + (ap.vs > 0 ? "+" : "") + Math.round(ap.vs * FPM)
    : ap.vert === "FLC" ? "FLC " + (num(ap.spd) ? Math.round(ap.spd * KT) : "")
    : ap.vert === "PIT" ? "PIT" : ""
  text("AP", MODE_COLS[0] - (ap.yd || ap.ydAlert ? 13 : 0), y, 13, ap.pending ? C.inactive : C.mode)
  if (!(ap.flashLat && blinkOff))
    text(ap.lat === "HDG" ? "HDG " + pad3(ap.hdg) : ap.lat === "NAV" ? "NAV" : "ROL", MODE_COLS[1], y, 13, C.mode)
  if (vert && !(ap.flashVert && blinkOff)) text(vert, MODE_COLS[2], y, 13, C.mode)
  for (const [str, x] of [[ap.latArmed, MODE_COLS[1]], [ap.vertArmed, MODE_COLS[2]]]) {
    if (!str) continue
    // (12 px on an opaque box: at 10 px on a faint box over the sky it went unnoticed, 2026-12-06)
    ctx.font = "bold 12px sans-serif"
    const w = ctx.measureText(str).width + 10
    ctx.fillStyle = "rgba(10,12,16,0.85)"; ctx.fillRect(x - w / 2, yArmed - 8, w, 16)
    text(str, x, yArmed, 12, C.line)
  }
}

// speed warnings, in their own spot at the top of the speed tape
function speedFlags(ap) {
  if (!(ap && ap.lowSpeed)) return
  const w = SPD.w + 4, x = SPD.x - 4, y = SPD.y + 4
  ctx.fillStyle = "rgba(0,0,0,0.85)"; ctx.fillRect(x, y, w, 18)
  ctx.strokeStyle = C.inactive; ctx.lineWidth = 1.5; ctx.strokeRect(x, y, w, 18)
  text("LOW SPD", x + w / 2, y + 9, 11, C.inactive)
}

function status(s) {
  let x = 6
  const y = H - 12
  ctx.font = "12px sans-serif"; ctx.textBaseline = "middle"; ctx.textAlign = "left"
  for (const src of arr(s.sources)) {
    ctx.fillStyle = C[src.state] || C.dim
    ctx.beginPath(); ctx.arc(x + 5, y, 5, 0, 2 * Math.PI); ctx.fill()
    const str = src.name + (src.state !== "ok" && src.reason ? ": " + src.reason : "")
    ctx.fillStyle = C.text; ctx.fillText(str, x + 14, y)
    x += 14 + ctx.measureText(str).width + 14
  }
  ctx.fillStyle = "rgba(238,241,244,0.3)"; ctx.textAlign = "right"
  ctx.fillText(BUILD + (s.luaLoadedAt ? " · lua " + s.luaLoadedAt : ""), W - 4, y)
}

function draw() {
  if (!ctx) return
  fit()
  ctx.clearRect(-W, -H, 3 * W, 3 * H)
  ctx.fillStyle = "rgba(10,12,16,0.55)"; ctx.fillRect(0, 0, W, H)
  const state = props.state
  if (!state) {
    text("Waiting for beamngFlight_core…", W / 2, H / 2, 16, C.dim)
    return
  }
  const f = state.fields || {}, from = state.from || {}, ap = state.ap
  attitude(f); speed(f, ap); speedFlags(ap); altitude(f, from, ap); vsi(f, ap); heading(f, from, ap, state.dto)
  radarAlt(f, num(state.raZero), state.plane === true); cdi(state.nav); dtoLine(state.nav, state.dto); corners(f); modes(ap); status(state)
  if (state.plane === false || state.plane === undefined || state.plane === null) {
    ctx.fillStyle = "rgba(10,12,16,0.7)"; ctx.fillRect(0, 0, W, H - 26)
    text(state.plane === false ? "Not a plane (no airplaneSurfaces, no profile)" : (state.vehId ? "Checking the vehicle…" : "No vehicle"),
      W / 2, H / 2 - 10, 18, C.text)
  }
}

onMounted(() => { ctx = canvas.value.getContext("2d"); draw() })
watch(() => props.state, draw)
</script>

<style scoped>
.bnf-pfd { display: block; }
</style>
