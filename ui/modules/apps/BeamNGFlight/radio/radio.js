// The radio's audio out (docs/feature-specs/radio.md, #97): what each receiver hears, made into sound with Web Audio.
// Lua decides what is heard and how well (lua/ge/extensions/beamngFlight/radio.lua) and sends 'BeamNGFlightRadio'
// when that changes; this turns it into sound.
//
// One channel per receiver the audio panel lets through (COM 1 for now):
//   station audio -> band 280-2700 Hz (steep top) -> compressor -> voice level -> flutter --+
//   white noise -> the same band -+-> hiss level ------------------------------------------+-> squelch gate -+
//                                 +-> crackle (pops) -------------------------------------+                 |
//                                 +-> squelch tail (a burst as the squelch closes) -------------------------+-> volume -> master
// - Station audio: a looping text station (ATIS, AWOS) will be spoken by the speech engine (#95); until then every
//   text station plays one test clip (test-voice.ogg, made offline with the ATIS voice settings, dev/voice/README.md),
//   starting where the broadcast is (ageS from Lua, game seconds), as a continuous broadcast does.
// - Signal (0-1, from Lua): as it weakens, the voice gets quieter and the hiss louder (a real receiver's automatic gain
//   turns up as the signal drops). Near the edge of reception it also breaks up, as a weak AM signal does:
//   - flutter: the voice swells and dips a few times a second (reflections, the plane moving), deeper as it weakens;
//   - squelch chatter: in the last part of the fade the squelch closes for moments, so voice and hiss come and go;
//   - crackle: short pops of static, more often as it weakens;
//   - squelch tail: each time the squelch closes (a chatter dropout, the station lost, tuned away) a short burst of
//     noise, as a real receiver gives before it goes quiet.
//   A scheduler (tick, 10 times a second) plans these a quarter of a second ahead on each channel.
// - No station: the automatic squelch keeps the channel silent, unless the pilot overrides it (squelch on), then the
//   hiss alone is heard, as a real COM.
// - Master: the game's master volume x Intercom x our trim, and 0 while the game is paused (worked out by Lua): this
//   sound plays outside the game's mixer (docs/QUIRKS.md).
// The band and compressor settings come from the ATIS voice tuning (docs/feature-specs/atis.md "Radio path"); the
// weak-signal effects are ours, tuned by ear (dark, 2026-12-09).
import { reactive } from "vue"
import { radioAudio, radio } from "../shared/common.js"

const CLIP_URL = "/ui/modules/apps/BeamNGFlight/radio/test-voice.ogg"

// the radio chain and the signal curve (dB, s, per s); tuned by ear (spec, Open 2)
const AUDIO = {
  bandLowHz: 280, bandHighHz: 2700,
  compressor: { threshold: -23, knee: 6, ratio: 6, attack: 0.003, release: 0.15 },
  voiceWeakDb: -12,        // the voice at the edge of reception, relative to full signal
  hissDb: -40,             // the hiss under a full signal
  hissWeakDb: -20,         // the hiss at the edge of reception
  hissOpenDb: -22,         // the hiss with the squelch overridden and nothing received
  glideS: 0.08,            // level changes glide with this time constant (Lua sends 4 times a second at most)
  flutterFrom: 0.7,        // flutter starts below this signal
  flutterDb: 9,            // and dips up to this deep at the edge
  flutterSegS: [0.08, 0.3],   // each swell or dip lasts this long (random)
  chatterFrom: 0.3,        // squelch chatter starts below this signal
  chatterOpenS: [0.15, 0.6],  // the squelch stays open this long between dropouts (random)
  chatterGapS: [0.05, 0.3],   // a dropout lasts this long (random)
  crackleBasePerS: 0.2,    // pops a second under a full signal
  crackleWeakPerS: 6,      // and at the edge
  crackleDb: [-34, -16],   // a pop's level (random)
  crackleS: [0.003, 0.015],   // and length
  tailDb: -16,             // the squelch tail's level
  tailS: 0.15,             // and length (station lost, tuned away)
  tailChatterS: 0.05,      // a shorter one at each chatter dropout
}
const TICK_MS = 100, AHEAD_S = 0.25, MAX_EVENTS = 20   // the scheduler: how often, how far ahead, events per tick cap

// what the UI knows of the radios: the last message from Lua (the RADIO page reads it later, #99), and trouble here
export const RADIO = reactive({ msg: null, error: null })

let ctx = null, master = null, noise = null, ticker = null
let clip = null, clipLoading = null
// receiver key ('com1') -> its nodes, the station playing, and the scheduler's state
const channels = {}

const dbToGain = db => Math.pow(10, db / 20)
const rand = ([a, b]) => a + Math.random() * (b - a)

function fail(where, e) {
  const text = "radio audio: " + where + ": " + (e && e.message || e)
  if (RADIO.error === text) return
  RADIO.error = text
  console.error("beamngFlight " + text)
  radioAudio(text)
}

function glide(param, value) {
  param.cancelScheduledValues(ctx.currentTime)
  param.setTargetAtTime(value, ctx.currentTime, AUDIO.glideS)
}

// a param back to a steady value now, its plans dropped
function settle(param, value) {
  param.cancelScheduledValues(ctx.currentTime)
  param.setValueAtTime(value, ctx.currentTime)
}

// one radio band: high-pass twice, low-pass three times (the steep top of a real radio's audio)
function band(input) {
  let node = input
  const add = (type, f) => {
    const b = ctx.createBiquadFilter(); b.type = type; b.frequency.value = f; b.Q.value = Math.SQRT1_2
    node.connect(b); node = b
  }
  add("highpass", AUDIO.bandLowHz); add("highpass", AUDIO.bandLowHz)
  add("lowpass", AUDIO.bandHighHz); add("lowpass", AUDIO.bandHighHz); add("lowpass", AUDIO.bandHighHz)
  return node
}

function makeChannel() {
  const g = () => ctx.createGain()
  const ch = { input: g(), voice: g(), flutter: g(), hiss: g(), crackle: g(), tail: g(), gate: g(), volume: g(),
    src: null, stationId: null, open: false, signal: 0, receiving: false, nextFlutter: 0, nextChatter: 0,
    nextCrackle: 0 }
  const comp = ctx.createDynamicsCompressor()
  const c = AUDIO.compressor
  comp.threshold.value = c.threshold; comp.knee.value = c.knee; comp.ratio.value = c.ratio
  comp.attack.value = c.attack; comp.release.value = c.release
  band(ch.input).connect(comp); comp.connect(ch.voice); ch.voice.connect(ch.flutter); ch.flutter.connect(ch.gate)
  const hissBand = band(noise)
  hissBand.connect(ch.hiss); ch.hiss.connect(ch.gate)
  hissBand.connect(ch.crackle); ch.crackle.connect(ch.gate)
  hissBand.connect(ch.tail); ch.tail.connect(ch.volume)
  ch.gate.connect(ch.volume)
  for (const n of [ch.voice, ch.hiss, ch.crackle, ch.tail, ch.volume]) n.gain.value = 0
  ch.flutter.gain.value = 1; ch.gate.gain.value = 1
  ch.volume.connect(master)
  return ch
}

// a burst of noise as the squelch closes, at time `at`, `len` s long
function tail(ch, at, len) {
  const p = ch.tail.gain, peak = dbToGain(AUDIO.tailDb)
  p.setValueAtTime(0, at)
  p.linearRampToValueAtTime(peak, at + 0.004)
  p.setValueAtTime(peak, at + len * 0.6)
  p.linearRampToValueAtTime(0, at + len)
}

function stopSource(ch) {
  if (ch.src) { try { ch.src.stop() } catch (e) { /* already stopped */ } ch.src.disconnect(); ch.src = null }
  ch.stationId = null
}

// the station's audio from where its broadcast is now (ageS: game seconds into it)
function startSource(ch, station) {
  stopSource(ch)
  ch.stationId = station.id
  if (!clip) return   // (started when the clip has loaded: apply() runs again then)
  const src = ctx.createBufferSource()
  src.buffer = clip; src.loop = true
  src.connect(ch.input)
  const at = ((Number(station.ageS) || 0) % clip.duration + clip.duration) % clip.duration
  src.start(0, at)
  ch.src = src
}

function loadClip() {
  if (clipLoading) return
  clipLoading = fetch(CLIP_URL)
    .then(r => { if (!r.ok) throw new Error(CLIP_URL + ": " + r.status); return r.arrayBuffer() })
    .then(buf => ctx.decodeAudioData(buf))
    .then(b => { clip = b; console.log("beamngFlight radio audio: test clip loaded, " + b.duration.toFixed(1) + " s");
      for (const k in channels) channels[k].stationId = null   // (restart the sources now that there is audio)
      if (RADIO.msg) apply(RADIO.msg) })
    .catch(e => fail("loading the test clip", e))
}

// receiving stopped (station lost, tuned away, panel off): the weak-signal effects end, steady again
function calm(ch) {
  settle(ch.flutter.gain, 1); settle(ch.gate.gain, 1); settle(ch.crackle.gain, 0)
  ch.receiving = false
}

function apply(msg) {
  if (!ctx || !msg) return
  glide(master.gain, Math.max(0, Number(msg.master) || 0))
  const rx = msg.rx || {}, heardBy = (msg.panel && msg.panel.rx) || {}
  for (const key in rx) {
    const r = rx[key]
    let ch = channels[key]
    if (!heardBy[key]) {
      if (ch) { stopSource(ch); calm(ch); ch.open = false; glide(ch.volume.gain, 0) }
      continue
    }
    if (!ch) ch = channels[key] = makeChannel()
    const st = r.station, s = st ? Math.max(0, Math.min(1, Number(r.signal) || 0)) : 0
    const receiving = !!(st && s > 0)
    const open = receiving || !!r.squelch
    if (ch.open && !open) tail(ch, ctx.currentTime, AUDIO.tailS)   // (the squelch closes)
    ch.open = open
    ch.signal = receiving ? s : 0
    if (receiving) {
      if (ch.stationId !== st.id) startSource(ch, st)
      if (!ch.receiving) { ch.receiving = true; ch.nextFlutter = ch.nextChatter = ch.nextCrackle = ctx.currentTime }
      glide(ch.voice.gain, dbToGain(AUDIO.voiceWeakDb * (1 - s)))
      glide(ch.hiss.gain, dbToGain(AUDIO.hissDb + (AUDIO.hissWeakDb - AUDIO.hissDb) * (1 - s)))
    } else {
      // nothing received: the squelch closes (silence), or overridden, the hiss alone
      if (ch.stationId) stopSource(ch)
      if (ch.receiving) calm(ch)
      glide(ch.voice.gain, 0)
      glide(ch.hiss.gain, r.squelch ? dbToGain(AUDIO.hissOpenDb) : 0)
    }
    const v = Math.max(0, Math.min(1, Number(r.volume) || 0))
    glide(ch.volume.gain, v * v)   // (a volume knob's taper: half way is about a quarter of the power)
  }
}

// The weak-signal effects for the next AHEAD_S on each receiving channel: each kind keeps the time up to which it is
// planned (next*) and adds events past it. Events go on in time order and are never undone while receiving, so the
// params' ramps stay in order. Bounded: MAX_EVENTS per kind per tick.
function tick() {
  if (!ctx) return
  const now = ctx.currentTime, until = now + AHEAD_S
  for (const key in channels) {
    const ch = channels[key]
    if (!ch.receiving) continue
    const s = ch.signal
    if (ch.nextFlutter < now) ch.nextFlutter = now
    if (ch.nextChatter < now) ch.nextChatter = now
    if (ch.nextCrackle < now) ch.nextCrackle = now
    // flutter: ramps to a random dip, deeper as the signal weakens (1 = none above flutterFrom)
    const depth = AUDIO.flutterDb * Math.max(0, Math.min(1, (AUDIO.flutterFrom - s) / AUDIO.flutterFrom))
    for (let n = 0; n < MAX_EVENTS && ch.nextFlutter < until; n++) {
      ch.nextFlutter += rand(AUDIO.flutterSegS)
      ch.flutter.gain.linearRampToValueAtTime(dbToGain(-depth * Math.random()), ch.nextFlutter)
    }
    // squelch chatter: open for a while, then (more likely as the signal weakens) a short dropout with a small tail.
    // The chance is squared: rare just under chatterFrom, common only near the bottom (dark, 2026-12-09)
    const p = Math.pow(Math.max(0, Math.min(1, (AUDIO.chatterFrom - s) / AUDIO.chatterFrom)), 2)
    for (let n = 0; n < MAX_EVENTS && ch.nextChatter < until; n++) {
      const closeAt = ch.nextChatter + rand(AUDIO.chatterOpenS)
      if (p > 0 && Math.random() < p) {
        const gap = rand(AUDIO.chatterGapS)
        ch.gate.gain.setValueAtTime(1, closeAt)
        ch.gate.gain.linearRampToValueAtTime(0, closeAt + 0.004)
        ch.gate.gain.setValueAtTime(0, closeAt + gap)
        ch.gate.gain.linearRampToValueAtTime(1, closeAt + gap + 0.004)
        tail(ch, closeAt, AUDIO.tailChatterS)
        ch.nextChatter = closeAt + gap + 0.004
      } else {
        ch.nextChatter = closeAt
      }
    }
    // crackle: pops at random times (a Poisson process), more often as the signal weakens
    const rate = AUDIO.crackleBasePerS + (AUDIO.crackleWeakPerS - AUDIO.crackleBasePerS) * (1 - s) * (1 - s)
    for (let n = 0; n < MAX_EVENTS && ch.nextCrackle < until; n++) {
      ch.nextCrackle += -Math.log(1 - Math.random()) / rate
      const at = ch.nextCrackle, len = rand(AUDIO.crackleS)
      ch.crackle.gain.setValueAtTime(dbToGain(rand(AUDIO.crackleDb)), at)
      ch.crackle.gain.linearRampToValueAtTime(0, at + len)
    }
  }
}

// for tests (docs/TESTING.md): window.__bnfRadioInfo() through be:executeJS
window.__bnfRadioInfo = () => ({
  ctx: ctx ? ctx.state : "none", clip: clip ? clip.duration : null, error: RADIO.error,
  master: master ? master.gain.value : null,
  channels: Object.fromEntries(Object.entries(channels).map(([k, c]) => [k, { station: c.stationId, playing: !!c.src,
    signal: c.signal, voice: c.voice.gain.value, hiss: c.hiss.gain.value, flutter: c.flutter.gain.value,
    gate: c.gate.gain.value, volume: c.volume.gain.value }])),
})

// the 'BeamNGFlightRadio' event
export function radioMessage(msg) {
  RADIO.msg = msg || null
  try { apply(msg) } catch (e) { fail("applying the radio state", e) }
}

// start the audio (the app mounting). A remount (the app's files edited) makes a new module instance: the old one's
// context is closed first, or its sound would play on under the new one.
export function startRadio() {
  try {
    if (window.__bnfRadioCtx) { try { window.__bnfRadioCtx.close() } catch (e) { /* gone */ } }
    if (window.__bnfRadioTicker) clearInterval(window.__bnfRadioTicker)
    ctx = new AudioContext()
    window.__bnfRadioCtx = ctx
    if (ctx.state !== "running") ctx.resume()
    master = ctx.createGain(); master.gain.value = 0; master.connect(ctx.destination)
    // white noise, 2 s looped, shared by every channel's hiss, crackle and tail
    const len = ctx.sampleRate * 2, buf = ctx.createBuffer(1, len, ctx.sampleRate), d = buf.getChannelData(0)
    for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1
    noise = ctx.createBufferSource(); noise.buffer = buf; noise.loop = true; noise.start()
    ticker = window.__bnfRadioTicker = setInterval(() => { try { tick() } catch (e) { fail("weak-signal effects", e) } }, TICK_MS)
    RADIO.error = null
    radioAudio(null)
    radio("get")   // (the state now, rather than at Lua's next resend)
    loadClip()
  } catch (e) { fail("starting", e) }
}

export function stopRadio() {
  if (ticker) { clearInterval(ticker); if (window.__bnfRadioTicker === ticker) window.__bnfRadioTicker = null; ticker = null }
  if (!ctx) return
  try { ctx.close() } catch (e) { /* gone */ }
  if (window.__bnfRadioCtx === ctx) window.__bnfRadioCtx = null
  ctx = null
  for (const k in channels) delete channels[k]
}
