// Prototype Klatt-style formant synthesizer (cascade for voicing, parallel for frication), driven by espeak-ng's
// phoneme timing and a pitch track. node klatt.mjs in.json out.raw  (raw s16le mono 22050 Hz)
import fs from "fs"

const FS = 22050, T = 1 / FS, FRAME = 110            // parameter update every ~5 ms
// atis1 voice: formant scale per formant (espeak "formant N freq% ..."), from dev/voice/atis1
const SCALE = [0.85, 0.85, 0.86, 0.95, 1.05]
// and its strength per formant (espeak "height %"), added after the cascade as a moving peak / dip per formant
const STRENGTH = [1.6, 1.3, 0.9, 0.6, 0.5]
const F4 = 3500 * SCALE[3], F5 = 4100 * SCALE[4], F6 = 4900
const B4 = 250 * 0.77, B5 = 300 * 0.73   // atis1's width % for F4 / F5

// phoneme targets: adult male (Klatt 1980 / Peterson-Barney style values), F1-F3 Hz, then [to F1-F3] for glides in
// diphthongs. k: kind V vowel, D diphthong, L liquid/glide, N nasal, F fricative, S stop, A affricate, H h, P pause
const V = (f, b = [60, 90, 150]) => ({ k: "V", f, b })
const D = (f, to) => ({ k: "D", f, to, b: [60, 90, 150] })
const PH = {
  "i:": V([310, 2020, 2960]), i: V([330, 1950, 2800]), I: V([400, 1800, 2570]), I2: V([420, 1700, 2500]),
  "I#": V([440, 1600, 2500]), E: V([530, 1680, 2500]), a: V([620, 1660, 2430]), "a#": V([560, 1500, 2450]),
  A: V([700, 1220, 2600]), "A:": V([700, 1220, 2600]), "0": V([680, 1100, 2550]), O: V([600, 990, 2570]),
  "O:": V([600, 990, 2570]), O2: V([600, 990, 2570]), V: V([620, 1220, 2550]), U: V([450, 1100, 2350]),
  "u:": V([350, 1250, 2200]), "@": V([500, 1500, 2500]), "@-": V([500, 1500, 2500]), "3": V([470, 1270, 1540]),
  "3:": V([470, 1270, 1540]),
  eI: D([480, 1720, 2520], [330, 2200, 2700]), aI: D([660, 1200, 2550], [400, 1880, 2500]),
  aU: D([640, 1230, 2550], [420, 940, 2350]), OI: D([550, 960, 2400], [360, 1820, 2450]),
  oU: D([540, 1100, 2300], [450, 1000, 2350]), "i@": D([330, 2050, 2800], [450, 1400, 1700]),
  "e@": D([530, 1680, 2500], [470, 1300, 1600]), "o@": D([560, 1000, 2400], [470, 1250, 1600]),
  "@L": { k: "L", f: [450, 900, 2700], b: [80, 120, 160] },
  w: { k: "L", f: [290, 610, 2150], b: [50, 80, 60] }, j: { k: "L", f: [260, 2070, 3020], b: [40, 250, 500] },
  r: { k: "L", f: [310, 1060, 1380], b: [70, 100, 120] }, l: { k: "L", f: [310, 1050, 2880], b: [50, 100, 280] },
  m: { k: "N", f: [280, 1100, 2130], b: [60, 200, 200], fnz: 750 },
  n: { k: "N", f: [280, 1600, 2600], b: [60, 300, 300], fnz: 1450 },
  N: { k: "N", f: [280, 2000, 2900], b: [60, 300, 300], fnz: 2200 },
  // fricatives: fr = parallel amplitudes [A2, A3, A4, A5, A6, bypass], dB-ish relative
  f: { k: "F", f: [340, 1100, 2080], b: [200, 120, 150], fr: [0, 0, 0, 0, 0, 0.5], vo: 0 },
  T: { k: "F", f: [320, 1290, 2540], b: [200, 90, 200], fr: [0, 0, 0, 0, 0.15, 0.3], vo: 0 },
  s: { k: "F", f: [320, 1390, 2530], b: [200, 80, 200], fr: [0, 0, 0, 0.1, 1.0, 0], vo: 0 },
  S: { k: "F", f: [300, 1840, 2750], b: [200, 100, 300], fr: [0, 0.8, 0.5, 0.5, 0.4, 0], vo: 0 },
  v: { k: "F", f: [220, 1100, 2080], b: [60, 90, 120], fr: [0, 0, 0, 0, 0, 0.25], vo: 0.5 },
  D: { k: "F", f: [270, 1290, 2540], b: [60, 80, 170], fr: [0, 0, 0, 0, 0.1, 0.15], vo: 0.5 },
  z: { k: "F", f: [240, 1390, 2530], b: [70, 60, 180], fr: [0, 0, 0, 0.05, 0.5, 0], vo: 0.5 },
  Z: { k: "F", f: [300, 1840, 2750], b: [60, 90, 200], fr: [0, 0.4, 0.3, 0.3, 0.2, 0], vo: 0.5 },
  h: { k: "H" },
  // stops: locus formants, burst spectrum (as fr), voiced?, aspirated?
  p: { k: "S", f: [400, 900, 2100], b: [300, 190, 250], fr: [0, 0, 0, 0, 0, 0.8], vo: 0, asp: 1 },
  b: { k: "S", f: [200, 900, 2100], b: [60, 90, 130], fr: [0, 0, 0, 0, 0, 0.5], vo: 1, asp: 0 },
  t: { k: "S", f: [400, 1700, 2600], b: [300, 190, 250], fr: [0, 0, 0.5, 0.6, 0.8, 0], vo: 0, asp: 1 },
  "t#": { k: "S", f: [300, 1700, 2600], b: [100, 130, 250], fr: [0, 0, 0.2, 0.3, 0.3, 0], vo: 1, asp: 0, flap: 1 },
  d: { k: "S", f: [200, 1700, 2600], b: [60, 100, 170], fr: [0, 0, 0.4, 0.4, 0.5, 0], vo: 1, asp: 0 },
  k: { k: "S", f: [350, 1800, 2400], b: [300, 190, 250], fr: [0.4, 0.8, 0.4, 0.2, 0, 0], vo: 0, asp: 1 },
  g: { k: "S", f: [200, 1990, 2850], b: [60, 150, 280], fr: [0.4, 0.7, 0.3, 0.2, 0, 0], vo: 1, asp: 0 },
  tS: { k: "A", f: [350, 1800, 2820], b: [200, 90, 300], fr: [0, 0.8, 0.5, 0.5, 0.4, 0], vo: 0 },
  dZ: { k: "A", f: [260, 1800, 2820], b: [60, 80, 270], fr: [0, 0.5, 0.3, 0.3, 0.2, 0], vo: 1 },
  _: { k: "P" }, "_:": { k: "P" },
}

// peak: scaled to about unity gain at the resonance (the parallel branch), else unity at 0 Hz (cascade, Klatt's way)
function resonator(peak = false) {
  let a = 1, b = 0, c = 0, y1 = 0, y2 = 0
  return {
    set(f, bw) {
      const r = Math.exp(-Math.PI * bw * T), th = 2 * Math.PI * f * T
      c = -r * r; b = 2 * r * Math.cos(th); a = peak ? (1 - r * r) * Math.sin(th) : 1 - b - c
    },
    run(x) { const y = a * x + b * y1 + c * y2; y2 = y1; y1 = y; return y },
  }
}
function antiresonator() {   // zero: inverse of a resonator
  let a = 1, b = 0, c = 0, x1 = 0, x2 = 0
  return {
    set(f, bw) {
      const cc = -Math.exp(-2 * Math.PI * bw * T), bb = 2 * Math.exp(-Math.PI * bw * T) * Math.cos(2 * Math.PI * f * T)
      const aa = 1 - bb - cc; a = 1 / aa; b = -bb / aa; c = -cc / aa
    },
    run(x) { const y = a * x + b * x1 + c * x2; x2 = x1; x1 = x; return y },
  }
}

const inp = JSON.parse(fs.readFileSync(process.argv[2], "utf8"))
const N = inp.total, nf = Math.ceil(N / FRAME) + 1
const segs = inp.segs.map(s => {
  const raw = s.ph, stress = raw.startsWith("'") ? 2 : raw.startsWith(",") ? 1 : 0
  const name = raw.replace(/^['",]/, "")
  return { ...s, name, stress, p: PH[name] || (console.error("unknown phoneme", name), PH["@"]) }
})

// formant keyframes (time in samples -> F1-F3, B1-B3), interpolated linearly: coarticulation for free
const keys = []
const key = (t, f, b) => keys.push({ t, f, b })
for (let i = 0; i < segs.length; i++) {
  const s = segs[i], d = s.end - s.start, p = s.p
  if (p.k === "P" || p.k === "H") continue
  if (p.k === "D") { key(s.start + 0.2 * d, p.f, p.b); key(s.start + 0.85 * d, p.to, p.b) }
  else if (p.k === "V") { key(s.start + 0.3 * d, p.f, p.b); key(s.start + 0.7 * d, p.f, p.b) }
  else if (p.k === "S") key(s.start + 0.5 * d, p.f, p.b)
  else key(s.start + 0.5 * d, p.f, p.b)
}
keys.sort((x, y) => x.t - y.t)
function formantsAt(t) {
  if (!keys.length) return { f: [500, 1500, 2500], b: [60, 90, 150] }
  if (t <= keys[0].t) return keys[0]
  for (let i = 1; i < keys.length; i++) if (t <= keys[i].t) {
    const a = keys[i - 1], z = keys[i], u = (t - a.t) / Math.max(1, z.t - a.t)
    return { f: a.f.map((v, j) => v + (z.f[j] - v) * u), b: a.b.map((v, j) => v + (z.b[j] - v) * u) }
  }
  return keys[keys.length - 1]
}

// per-frame source amplitudes: voicing AV, aspiration AH, frication AF with its spectrum, nasal zero
const AV = new Float32Array(nf), AH = new Float32Array(nf), AF = new Float32Array(nf)
const FR = Array.from({ length: nf }, () => [0, 0, 0, 0, 0, 0]), FNZ = new Float32Array(nf).fill(270)
for (const s of segs) {
  const p = s.p, f0 = Math.floor(s.start / FRAME), f1 = Math.ceil(s.end / FRAME), n = Math.max(1, f1 - f0)
  for (let fi = f0; fi < f1 && fi < nf; fi++) {
    const u = (fi - f0) / n
    const vowelAmp = s.stress === 2 ? 1 : s.stress === 1 ? 0.85 : 0.7
    switch (p.k) {
      case "V": case "D": AV[fi] = vowelAmp; break
      case "L": AV[fi] = p === PH["@L"] ? 0.7 : 0.55; break
      case "N": AV[fi] = 0.45; FNZ[fi] = p.fnz; break
      case "F": AV[fi] = p.vo * 0.5; AF[fi] = 0.5; FR[fi] = p.fr; break
      case "H": AH[fi] = 0.5; break
      case "A":
        if (u < 0.4) AV[fi] = p.vo * 0.1
        else { AF[fi] = 0.6; FR[fi] = p.fr; AV[fi] = p.vo * 0.4 }
        break
      case "S":
        if (p.flap) { AV[fi] = u < 0.5 ? 0.25 : 0.5; if (u >= 0.5 && u < 0.7) { AF[fi] = 0.3; FR[fi] = p.fr } break }
        if (u < 0.55) AV[fi] = p.vo * 0.12                         // closure (a voice bar if voiced)
        else if (u < 0.55 + 0.12) { AF[fi] = 1.0; FR[fi] = p.fr; AV[fi] = p.vo * 0.3 }   // burst
        else if (p.asp) AH[fi] = 0.6                               // aspiration into the vowel
        else AV[fi] = 0.5
        break
    }
  }
}
// smooth the amplitude tracks a little (no clicks): 3-frame average
for (const a of [AV, AH, AF]) { const c = Float32Array.from(a); for (let i = 1; i < nf - 1; i++) a[i] = (c[i - 1] + c[i] + c[i + 1]) / 3 }

// pitch: 10 ms track from espeak's own audio (atis1), unvoiced gaps filled
const f0At = (n) => { const i = Math.min(inp.f0.length - 1, Math.max(0, n / (FS * 0.01))), a = Math.floor(i), z = Math.min(inp.f0.length - 1, a + 1); return inp.f0[a] + (inp.f0[z] - inp.f0[a]) * (i - a) }

// synthesis
const R = [resonator(), resonator(), resonator(), resonator(), resonator()]          // cascade F1-F5
const NP = resonator(), NZ = antiresonator()
const EQ = [resonator(true), resonator(true), resonator(true), resonator(true), resonator(true)]
const P2 = resonator(true), P3 = resonator(true), P4 = resonator(true), P5 = resonator(true), P6 = resonator(true)   // parallel
const tilt = { y: 0 }
const out = new Float32Array(N)
let phase = 0, prevCasc = 0, prevPar = 0, seed = 12345
// Park-Miller generator: the product stays below 2^53, so it's exact in doubles and the Lua port (lua/ge/extensions/
// beamngFlight/klatt.lua) gets the very same noise
const noise = () => { seed = (seed * 16807) % 2147483647; return seed / 1073741823.5 - 1 }
const OQ = 0.6
NP.set(270, 100)
for (let fi = 0; fi < nf; fi++) {
  const t0 = fi * FRAME, fm = formantsAt(t0 + FRAME / 2)
  for (let j = 0; j < 3; j++) { R[j].set(fm.f[j] * SCALE[j], fm.b[j]); EQ[j].set(fm.f[j] * SCALE[j], fm.b[j]) }
  R[3].set(F4, B4); R[4].set(F5, B5); EQ[3].set(F4, B4); EQ[4].set(F5, B5)
  NZ.set(FNZ[fi], 100)
  P2.set(fm.f[1] * SCALE[1], 120); P3.set(fm.f[2] * SCALE[2], 200); P4.set(F4, 250); P5.set(F5, 300); P6.set(F6, 500)
  const av = AV[fi], ah = AH[fi], af = AF[fi], fr = FR[fi]
  for (let n = t0; n < Math.min(N, t0 + FRAME); n++) {
    // glottal source: derivative of a polynomial flow pulse (open quotient OQ), then a spectral tilt low-pass
    const f0 = f0At(n) * (1 + 0.005 * noise())
    phase += f0 * T; if (phase >= 1) phase -= 1
    let g = 0
    if (phase < OQ) { const x = phase / OQ; g = (2 * x - 3 * x * x) }
    tilt.y = 0.6 * g + 0.4 * tilt.y
    const voice = tilt.y * av * 2
    const asp = noise() * ah * (phase < OQ ? 1 : 0.6) * 0.5
    let c = NZ.run(NP.run(voice + asp))
    for (let j = 4; j >= 0; j--) c = R[j].run(c)
    let e = c
    for (let j = 0; j < 5; j++) e += (STRENGTH[j] - 1) * EQ[j].run(c)
    c = e
    const nz = noise() * af * 0.5
    const par = P2.run(nz * fr[0]) - P3.run(nz * fr[1]) + P4.run(nz * fr[2]) - P5.run(nz * fr[3]) + P6.run(nz * fr[4]) + nz * fr[5] * 0.3
    // radiation (first difference) on both branches
    out[n] = (c - prevCasc) + (par - prevPar) * 0.6
    prevCasc = c; prevPar = par
  }
}
let peak = 0; for (const v of out) peak = Math.max(peak, Math.abs(v))
const pcm = new Int16Array(N); for (let i = 0; i < N; i++) pcm[i] = Math.round(out[i] / peak * 0.9 * 32767)
fs.writeFileSync(process.argv[3], Buffer.from(pcm.buffer))
