-- The speech engine's synthesizer (#95, docs/feature-specs/atis.md): a Klatt-style formant synthesizer, our own, in
-- game Lua. It turns a list of phonemes (each with its start and end in samples) and a pitch track into a waveform;
-- what to say and how (the words' phonemes, their timing and pitch) comes from the front end, not from here.
--
-- How it makes a voice, in plain words (after Klatt 1980, "Software for a cascade/parallel formant synthesizer"):
-- - A source: for voiced sounds a glottal pulse (the vocal folds opening and closing at the pitch, f0), softened by
--   a low-pass (the "spectral tilt"); for h and aspiration, noise shaped by the same pulse; for s, f, sh and bursts,
--   noise ("frication").
-- - Formants: the resonances of the mouth and throat that make one vowel sound unlike another. Voicing goes through
--   five resonators in a row (the "cascade", F1-F5) plus a nasal pole / zero pair for m, n, ng. Frication goes
--   through resonators side by side (the "parallel" branch), each with its own level, which sets the hiss's colour.
-- - Each phoneme has target formants (textbook adult-male values, Klatt 1980 / Peterson-Barney); between targets the
--   formants slide linearly, which gives the smooth transitions of real speech (coarticulation) for free. Parameters
--   change every FRAME samples (~5 ms), the sound is made sample by sample.
-- - The voice is the ATIS voice settled by ear (dark, 2026-12-09): the formant scale of espeak-ng's `atis1` variant.
--
-- A render is a job that can stop and go on later (M.new, then job:step(seconds) each frame until it says done), so
-- a long message never holds up a frame. Each job carries its deadline (maxTime: game seconds until its sound must be
-- ready) for the frame scheduler to weigh (#106); until that exists the caller just gives it a time slice.
--
-- Pure Lua (LuaJIT's ffi for the buffers), no game calls: plain luajit runs it too (dev/voice/klatt/compare.py checks
-- it against the prototype, dev/voice/klatt/klatt.mjs, sample for sample).

local ffi = require('ffi')

local M = {}

local FS = 22050                -- samples a second
local T = 1 / FS
local FRAME = 110               -- parameter update every ~5 ms
local MAX_S = 60                -- longest render (s): one ATIS item is a few seconds; bounds every loop below
M.FS = FS

-- atis1 voice: formant scale per formant (espeak's "formant N freq% ..."), from dev/voice/atis1
local SCALE = { 0.85, 0.85, 0.86, 0.95, 1.05 }
-- and its strength per formant (espeak's height %): heavy F1 / F2, a dull top. A cascade sets the formants' levels
-- by itself, so these are added after it as an equalizer: a peak (or dip) at each formant, moving with it.
local STRENGTH = { 1.6, 1.3, 0.9, 0.6, 0.5 }
local F4, F5, F6 = 3500 * SCALE[4], 4100 * SCALE[5], 4900
local B4, B5 = 250 * 0.77, 300 * 0.73   -- (atis1's width % for F4 / F5)
local OQ = 0.6                  -- open quotient: the part of each pitch period the glottis is open

-- Phoneme targets (espeak-ng's phoneme names, which the front end uses): f = F1-F3 (Hz), b = their bandwidths,
-- to = where a diphthong glides to. k: kind: V vowel, D diphthong, L liquid / glide, N nasal (fnz: its zero), F
-- fricative, S stop, A affricate, H h, P pause. fr: the parallel branch's levels for frication [A2..A6, bypass];
-- vo: voiced; asp: aspirated after the burst; flap: the tapped t of "water".
local function V(f, b) return { k = 'V', f = f, b = b or { 60, 90, 150 } } end
local function D(f, to) return { k = 'D', f = f, to = to, b = { 60, 90, 150 } } end
local PH = {
  ['i:'] = V{ 310, 2020, 2960 }, i = V{ 330, 1950, 2800 }, I = V{ 400, 1800, 2570 }, I2 = V{ 420, 1700, 2500 },
  ['I#'] = V{ 440, 1600, 2500 }, E = V{ 530, 1680, 2500 }, a = V{ 620, 1660, 2430 }, ['a#'] = V{ 560, 1500, 2450 },
  A = V{ 700, 1220, 2600 }, ['A:'] = V{ 700, 1220, 2600 }, ['0'] = V{ 680, 1100, 2550 }, O = V{ 600, 990, 2570 },
  ['O:'] = V{ 600, 990, 2570 }, O2 = V{ 600, 990, 2570 }, V = V{ 620, 1220, 2550 }, U = V{ 450, 1100, 2350 },
  ['u:'] = V{ 350, 1250, 2200 }, ['@'] = V{ 500, 1500, 2500 }, ['@-'] = V{ 500, 1500, 2500 },
  ['3'] = V{ 470, 1270, 1540 }, ['3:'] = V{ 470, 1270, 1540 },
  eI = D({ 480, 1720, 2520 }, { 330, 2200, 2700 }), aI = D({ 660, 1200, 2550 }, { 400, 1880, 2500 }),
  aU = D({ 640, 1230, 2550 }, { 420, 940, 2350 }), OI = D({ 550, 960, 2400 }, { 360, 1820, 2450 }),
  oU = D({ 540, 1100, 2300 }, { 450, 1000, 2350 }), ['i@'] = D({ 330, 2050, 2800 }, { 450, 1400, 1700 }),
  ['e@'] = D({ 530, 1680, 2500 }, { 470, 1300, 1600 }), ['o@'] = D({ 560, 1000, 2400 }, { 470, 1250, 1600 }),
  ['@L'] = { k = 'L', f = { 450, 900, 2700 }, b = { 80, 120, 160 } },
  w = { k = 'L', f = { 290, 610, 2150 }, b = { 50, 80, 60 } }, j = { k = 'L', f = { 260, 2070, 3020 }, b = { 40, 250, 500 } },
  r = { k = 'L', f = { 310, 1060, 1380 }, b = { 70, 100, 120 } }, l = { k = 'L', f = { 310, 1050, 2880 }, b = { 50, 100, 280 } },
  m = { k = 'N', f = { 280, 1100, 2130 }, b = { 60, 200, 200 }, fnz = 750 },
  n = { k = 'N', f = { 280, 1600, 2600 }, b = { 60, 300, 300 }, fnz = 1450 },
  N = { k = 'N', f = { 280, 2000, 2900 }, b = { 60, 300, 300 }, fnz = 2200 },
  f = { k = 'F', f = { 340, 1100, 2080 }, b = { 200, 120, 150 }, fr = { 0, 0, 0, 0, 0, 0.5 }, vo = 0 },
  T = { k = 'F', f = { 320, 1290, 2540 }, b = { 200, 90, 200 }, fr = { 0, 0, 0, 0, 0.15, 0.3 }, vo = 0 },
  s = { k = 'F', f = { 320, 1390, 2530 }, b = { 200, 80, 200 }, fr = { 0, 0, 0, 0.1, 1.0, 0 }, vo = 0 },
  S = { k = 'F', f = { 300, 1840, 2750 }, b = { 200, 100, 300 }, fr = { 0, 0.8, 0.5, 0.5, 0.4, 0 }, vo = 0 },
  v = { k = 'F', f = { 220, 1100, 2080 }, b = { 60, 90, 120 }, fr = { 0, 0, 0, 0, 0, 0.25 }, vo = 0.5 },
  D = { k = 'F', f = { 270, 1290, 2540 }, b = { 60, 80, 170 }, fr = { 0, 0, 0, 0, 0.1, 0.15 }, vo = 0.5 },
  z = { k = 'F', f = { 240, 1390, 2530 }, b = { 70, 60, 180 }, fr = { 0, 0, 0, 0.05, 0.5, 0 }, vo = 0.5 },
  Z = { k = 'F', f = { 300, 1840, 2750 }, b = { 60, 90, 200 }, fr = { 0, 0.4, 0.3, 0.3, 0.2, 0 }, vo = 0.5 },
  h = { k = 'H' },
  p = { k = 'S', f = { 400, 900, 2100 }, b = { 300, 190, 250 }, fr = { 0, 0, 0, 0, 0, 0.8 }, vo = 0, asp = 1 },
  b = { k = 'S', f = { 200, 900, 2100 }, b = { 60, 90, 130 }, fr = { 0, 0, 0, 0, 0, 0.5 }, vo = 1, asp = 0 },
  t = { k = 'S', f = { 400, 1700, 2600 }, b = { 300, 190, 250 }, fr = { 0, 0, 0.5, 0.6, 0.8, 0 }, vo = 0, asp = 1 },
  ['t#'] = { k = 'S', f = { 300, 1700, 2600 }, b = { 100, 130, 250 }, fr = { 0, 0, 0.2, 0.3, 0.3, 0 }, vo = 1, asp = 0, flap = 1 },
  d = { k = 'S', f = { 200, 1700, 2600 }, b = { 60, 100, 170 }, fr = { 0, 0, 0.4, 0.4, 0.5, 0 }, vo = 1, asp = 0 },
  k = { k = 'S', f = { 350, 1800, 2400 }, b = { 300, 190, 250 }, fr = { 0.4, 0.8, 0.4, 0.2, 0, 0 }, vo = 0, asp = 1 },
  g = { k = 'S', f = { 200, 1990, 2850 }, b = { 60, 150, 280 }, fr = { 0.4, 0.7, 0.3, 0.2, 0, 0 }, vo = 1, asp = 0 },
  tS = { k = 'A', f = { 350, 1800, 2820 }, b = { 200, 90, 300 }, fr = { 0, 0.8, 0.5, 0.5, 0.4, 0 }, vo = 0 },
  dZ = { k = 'A', f = { 260, 1800, 2820 }, b = { 60, 80, 270 }, fr = { 0, 0.5, 0.3, 0.3, 0.2, 0 }, vo = 1 },
  _ = { k = 'P' }, ['_:'] = { k = 'P' },
}
-- The rest of the sounds espeak-ng's English uses (in airport names, mostly): r-coloured vowels glide into 3 (the
-- vowel of "her"), the syllabic and end-of-word variants are their plain sounds, foreign sounds the nearest English one.
PH['A@'] = D({ 700, 1220, 2600 }, { 470, 1270, 1540 })   -- "car"
PH['O@'] = D({ 600, 990, 2570 }, { 470, 1270, 1540 })    -- "or"
PH['U@'] = D({ 450, 1100, 2350 }, { 470, 1270, 1540 })   -- "tour"
PH['i@3'] = D({ 310, 2020, 2960 }, { 470, 1270, 1540 })  -- "near"
PH['aI@'] = D({ 660, 1200, 2550 }, { 500, 1500, 2500 })  -- "fire" (said "fy-uh")
PH['aI3'] = D({ 660, 1200, 2550 }, { 470, 1270, 1540 })
PH.aa = PH.a                                              -- "bath" (en-us: as "cat")
PH['A~'] = PH.A                                           -- French nasal vowel
PH['l#'] = PH.l; PH['n-'] = PH.n; PH['r-'] = PH.r          -- syllabic / word-final variants
PH.t2 = PH.t                                              -- t before a nasal
PH['?'] = { k = 'P' }                                     -- glottal stop: a short silence
PH.x = PH.h                                               -- "ch" of Maastricht
local NO_FR = { 0, 0, 0, 0, 0, 0 }

-- A two-pole resonator (one formant). peak: about unity gain at the resonance (the parallel branch); else unity at
-- 0 Hz (the cascade, Klatt's way).
local function resonator(peak)
  return { a = 1, b = 0, c = 0, y1 = 0, y2 = 0, peak = peak }
end
local function rset(r, f, bw)
  local e = math.exp(-math.pi * bw * T)
  local th = 2 * math.pi * f * T
  r.c = -e * e
  r.b = 2 * e * math.cos(th)
  r.a = r.peak and (1 - e * e) * math.sin(th) or 1 - r.b - r.c
end
local function rrun(r, x)
  local y = r.a * x + r.b * r.y1 + r.c * r.y2
  r.y2 = r.y1; r.y1 = y
  return y
end
-- an antiresonator (a zero, the nasal's): the inverse of a resonator
local function zset(r, f, bw)
  local cc = -math.exp(-2 * math.pi * bw * T)
  local bb = 2 * math.exp(-math.pi * bw * T) * math.cos(2 * math.pi * f * T)
  local aa = 1 - bb - cc
  r.a = 1 / aa; r.b = -bb / aa; r.c = -cc / aa
end
local function zrun(r, x)
  local y = r.a * x + r.b * r.y1 + r.c * r.y2   -- (y1, y2 hold the past inputs here)
  r.y2 = r.y1; r.y1 = x
  return y
end

-- A render job from input = { total = samples, segs = { { ph = "'eI", start = n, ['end'] = n }, ... }, f0 = { Hz
-- every 10 ms } }; ph may carry a stress mark (' primary, , secondary). opts: maxTime (s, the deadline; recorded for
-- #106), log (fn(level, text)). Returns the job, or nil and why.
function M.new(input, opts)
  opts = opts or {}
  local log = opts.log or function() end
  if type(input) ~= 'table' or type(input.segs) ~= 'table' or type(input.f0) ~= 'table' or #input.f0 == 0 then
    return nil, 'klatt: input needs segs and f0'
  end
  local N = tonumber(input.total)
  if not N or N < 1 or N > MAX_S * FS then return nil, 'klatt: total ' .. tostring(input.total) .. ' samples out of range' end
  N = math.floor(N)
  local nf = math.ceil(N / FRAME) + 1

  -- phonemes: stress and name
  local segs, unknown = {}, {}
  for i, s in ipairs(input.segs) do
    local raw = tostring(s.ph or '')
    local first = raw:sub(1, 1)
    local stress = first == "'" and 2 or first == ',' and 1 or 0
    local name = (first == "'" or first == ',' or first == '"') and raw:sub(2) or raw
    local p = PH[name] or (name:sub(1, 1) == '_' and PH._) or nil   -- (espeak's pauses all start with _)
    if not p then
      if not unknown[name] then unknown[name] = true; log('W', 'klatt: unknown phoneme ' .. name .. ', said as @') end
      p = PH['@']
    end
    segs[i] = { start = tonumber(s.start) or 0, stop = tonumber(s['end']) or 0, name = name, stress = stress, p = p }
  end

  -- formant key points (time in samples -> F1-F3, B1-B3), slid between linearly; sorted by time, ties kept in order
  local keys = {}
  local function key(t, f, b) keys[#keys + 1] = { t = t, f = f, b = b, i = #keys + 1 } end
  for _, s in ipairs(segs) do
    local d, p = s.stop - s.start, s.p
    if p.k == 'D' then key(s.start + 0.2 * d, p.f, p.b); key(s.start + 0.85 * d, p.to, p.b)
    elseif p.k == 'V' then key(s.start + 0.3 * d, p.f, p.b); key(s.start + 0.7 * d, p.f, p.b)
    elseif p.k ~= 'P' and p.k ~= 'H' then key(s.start + 0.5 * d, p.f, p.b) end
  end
  table.sort(keys, function(x, y) if x.t ~= y.t then return x.t < y.t end return x.i < y.i end)

  -- per frame source levels: voicing AV, aspiration AH, frication AF with its spectrum FR, the nasal zero FNZ
  local AV, AH, AF = ffi.new('double[?]', nf), ffi.new('double[?]', nf), ffi.new('double[?]', nf)
  local FR, FNZ = {}, ffi.new('double[?]', nf)
  for fi = 0, nf - 1 do FR[fi] = NO_FR; FNZ[fi] = 270 end
  for _, s in ipairs(segs) do
    local p = s.p
    local f0, f1 = math.floor(s.start / FRAME), math.ceil(s.stop / FRAME)
    local n = math.max(1, f1 - f0)
    local vowelAmp = s.stress == 2 and 1 or s.stress == 1 and 0.85 or 0.7
    for fi = math.max(0, f0), math.min(f1, nf) - 1 do
      local u = (fi - f0) / n
      local k = p.k
      if k == 'V' or k == 'D' then AV[fi] = vowelAmp
      elseif k == 'L' then AV[fi] = s.name == '@L' and 0.7 or 0.55
      elseif k == 'N' then AV[fi] = 0.45; FNZ[fi] = p.fnz
      elseif k == 'F' then AV[fi] = p.vo * 0.5; AF[fi] = 0.5; FR[fi] = p.fr
      elseif k == 'H' then AH[fi] = 0.5
      elseif k == 'A' then
        if u < 0.4 then AV[fi] = p.vo * 0.1
        else AF[fi] = 0.6; FR[fi] = p.fr; AV[fi] = p.vo * 0.4 end
      elseif k == 'S' then
        if p.flap then
          AV[fi] = u < 0.5 and 0.25 or 0.5
          if u >= 0.5 and u < 0.7 then AF[fi] = 0.3; FR[fi] = p.fr end
        elseif u < 0.55 then AV[fi] = p.vo * 0.12                                    -- closure (a voice bar if voiced)
        elseif u < 0.55 + 0.12 then AF[fi] = 1.0; FR[fi] = p.fr; AV[fi] = p.vo * 0.3  -- burst
        elseif p.asp == 1 then AH[fi] = 0.6                                           -- aspiration into the vowel
        else AV[fi] = 0.5 end
      end
    end
  end
  -- smooth the level tracks a little (no clicks): 3-frame average
  local tmp = ffi.new('double[?]', nf)
  for _, a in ipairs({ AV, AH, AF }) do
    ffi.copy(tmp, a, nf * 8)
    for i = 1, nf - 2 do a[i] = (tmp[i - 1] + tmp[i] + tmp[i + 1]) / 3 end
  end

  local f0 = input.f0
  local cascade = { resonator(), resonator(), resonator(), resonator(), resonator() }
  local np, nz = resonator(), resonator()
  rset(np, 270, 100)
  local job = {
    maxTime = opts.maxTime, n = N, done = false, pcm = nil,
    -- state carried from one step to the next
    fi = 0, ki = 1, phase = 0, tiltY = 0, prevCasc = 0, prevPar = 0, seed = 12345,
    out = ffi.new('float[?]', N),   -- (float, as the prototype's Float32Array: the same rounding before scaling)
  }

  -- formants at sample t: slide between the key points around it. t only grows from frame to frame, so the search
  -- goes on from where it was (ki: the first key at or after t).
  local fm = { 500, 1500, 2500 }
  local bw = { 60, 90, 150 }
  local function formantsAt(t)
    local nk = #keys
    if nk == 0 then fm[1], fm[2], fm[3], bw[1], bw[2], bw[3] = 500, 1500, 2500, 60, 90, 150; return end
    local k1 = keys[1]
    if t <= k1.t then
      fm[1], fm[2], fm[3], bw[1], bw[2], bw[3] = k1.f[1], k1.f[2], k1.f[3], k1.b[1], k1.b[2], k1.b[3]; return
    end
    local ki = math.max(2, job.ki)
    while ki <= nk and keys[ki].t < t do ki = ki + 1 end   -- (bounded: ki only advances, up to nk + 1)
    job.ki = ki
    if ki > nk then
      local z = keys[nk]
      fm[1], fm[2], fm[3], bw[1], bw[2], bw[3] = z.f[1], z.f[2], z.f[3], z.b[1], z.b[2], z.b[3]; return
    end
    local a, z = keys[ki - 1], keys[ki]
    local u = (t - a.t) / math.max(1, z.t - a.t)
    for j = 1, 3 do
      fm[j] = a.f[j] + (z.f[j] - a.f[j]) * u
      bw[j] = a.b[j] + (z.b[j] - a.b[j]) * u
    end
  end

  -- pitch at sample n, from the 10 ms track
  local nf0 = #f0
  local function f0At(n)
    local i = math.min(nf0 - 1, math.max(0, n / (FS * 0.01)))
    local a = math.floor(i)
    local z = math.min(nf0 - 1, a + 1)
    return f0[a + 1] + (f0[z + 1] - f0[a + 1]) * (i - a)
  end

  local p2, p3, p4, p5, p6 = resonator(true), resonator(true), resonator(true), resonator(true), resonator(true)
  local eq = { resonator(true), resonator(true), resonator(true), resonator(true), resonator(true) }
  local out = job.out

  -- one frame: parameters set, then its samples made
  local function frame(fi)
    local t0 = fi * FRAME
    formantsAt(t0 + FRAME / 2)
    for j = 1, 3 do rset(cascade[j], fm[j] * SCALE[j], bw[j]); rset(eq[j], fm[j] * SCALE[j], bw[j]) end
    rset(cascade[4], F4, B4); rset(cascade[5], F5, B5)
    rset(eq[4], F4, B4); rset(eq[5], F5, B5)
    zset(nz, FNZ[fi], 100)
    rset(p2, fm[2] * SCALE[2], 120); rset(p3, fm[3] * SCALE[3], 200)
    rset(p4, F4, 250); rset(p5, F5, 300); rset(p6, F6, 500)
    local av, ah, af, fr = AV[fi], AH[fi], AF[fi], FR[fi]
    local phase, tiltY, prevCasc, prevPar, seed = job.phase, job.tiltY, job.prevCasc, job.prevPar, job.seed
    for n = t0, math.min(N, t0 + FRAME) - 1 do
      -- glottal source: the derivative of a polynomial flow pulse, then the spectral tilt's low-pass
      seed = (seed * 16807) % 2147483647
      local f = f0At(n) * (1 + 0.005 * (seed / 1073741823.5 - 1))   -- (a little jitter: less buzzy)
      phase = phase + f * T
      if phase >= 1 then phase = phase - 1 end
      local g = 0
      if phase < OQ then local x = phase / OQ; g = 2 * x - 3 * x * x end
      tiltY = 0.6 * g + 0.4 * tiltY
      local voice = tiltY * av * 2
      seed = (seed * 16807) % 2147483647
      local asp = (seed / 1073741823.5 - 1) * ah * (phase < OQ and 1 or 0.6) * 0.5
      local c = zrun(nz, rrun(np, voice + asp))
      for j = 5, 1, -1 do c = rrun(cascade[j], c) end
      local e = c
      for j = 1, 5 do e = e + (STRENGTH[j] - 1) * rrun(eq[j], c) end   -- (the formant strengths)
      c = e
      seed = (seed * 16807) % 2147483647
      local nzv = (seed / 1073741823.5 - 1) * af * 0.5
      local par = rrun(p2, nzv * fr[1]) - rrun(p3, nzv * fr[2]) + rrun(p4, nzv * fr[3]) - rrun(p5, nzv * fr[4])
        + rrun(p6, nzv * fr[5]) + nzv * fr[6] * 0.3
      -- lip radiation: the first difference, on both branches
      out[n] = (c - prevCasc) + (par - prevPar) * 0.6
      prevCasc = c; prevPar = par
    end
    job.phase, job.tiltY, job.prevCasc, job.prevPar, job.seed = phase, tiltY, prevCasc, prevPar, seed
  end

  -- the finished render scaled to 16-bit, its peak at 90 %: in two passes (find the peak, then scale), each done in
  -- chunks so it shares the time limit too (all at once it took ~20 ms for a 6 s item, #106)
  -- LATER: a fixed level instead of the peak, so an item could be sent in pieces while it's still being made
  local CHUNK = 4096
  local function finishStep(stop)
    if not job.pcm then job.k, job.peak, job.pcm = 0, 0, ffi.new('int16_t[?]', N) end   -- (zeros: silence stays silent)
    while job.k < N do   -- the peak (bounded: k advances by a chunk every pass)
      local peak = job.peak
      for i = job.k, math.min(N, job.k + CHUNK) - 1 do local v = math.abs(out[i]); if v > peak then peak = v end end
      job.peak, job.k = peak, math.min(N, job.k + CHUNK)
      if job.k >= N then job.c = 0 end
      if os.clock() >= stop then return end
    end
    local pcm, peak = job.pcm, job.peak
    if peak <= 0 then job.c = N end
    while job.c < N do   -- the scaling (bounded: c advances by a chunk every pass)
      for i = job.c, math.min(N, job.c + CHUNK) - 1 do pcm[i] = math.floor(out[i] / peak * 0.9 * 32767 + 0.5) end   -- (the prototype's order)
      job.c = math.min(N, job.c + CHUNK)
      if os.clock() >= stop then return end
    end
    job.out, job.done = nil, true
  end

  -- render frames until budget seconds have gone by (at least one frame a call), then the scaling; true once done
  function job:step(budget)
    if job.done then return true end
    local stop = os.clock() + (budget or 0)
    if job.fi < nf then
      repeat   -- (bounded: fi advances every pass, up to nf)
        frame(job.fi)
        job.fi = job.fi + 1
      until job.fi >= nf or os.clock() >= stop
    end
    if job.fi >= nf and os.clock() < stop then finishStep(stop) end
    return job.done
  end

  return job
end

return M
