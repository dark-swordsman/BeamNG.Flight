// The radio's audio out (docs/feature-specs/radio.md, #97): what each receiver hears, made into sound with Web Audio.
// Lua decides what is heard and how well (lua/ge/extensions/beamngFlight/radio.lua) and sends 'BeamNGFlightRadio'
// when that changes; this turns it into sound.
//
// One channel per receiver the audio panel lets through (COM 1 for now):
//   station audio -> band 280-2700 Hz (steep top) -> compressor -> voice level (by signal) --+
//   white hiss -> the same band ------------------------------> hiss level (by signal) -----+-> receiver volume -> master
// - Station audio: a looping text station (ATIS, AWOS) will be spoken by the speech engine (#95); until then every
//   text station plays one test clip (test-voice.ogg, made offline with the ATIS voice settings, dev/voice/README.md),
//   starting where the broadcast is (ageS from Lua, game seconds), as a continuous broadcast does.
// - Signal (0-1): as it weakens, the voice gets quieter and the hiss a little louder (dark, 2026-12-08; the curve is
//   AUDIO below, to tune by ear). No station: the automatic squelch keeps the channel silent, unless the pilot
//   overrides it (squelch on), then the hiss alone is heard, as a real COM.
// - Master: the game's master volume x Intercom x our trim, and 0 while the game is paused (worked out by Lua): this
//   sound plays outside the game's mixer (docs/QUIRKS.md).
// The band and compressor settings come from the ATIS voice tuning (docs/feature-specs/atis.md "Radio path").
import { reactive } from "vue"
import { radioAudio, radio } from "../shared/common.js"

const CLIP_URL = "/ui/modules/apps/BeamNGFlight/radio/test-voice.ogg"

// the radio chain and the signal curve (dB); tuned by ear later (spec, Open 2)
const AUDIO = {
  bandLowHz: 280, bandHighHz: 2700,
  compressor: { threshold: -23, knee: 6, ratio: 6, attack: 0.003, release: 0.15 },
  voiceWeakDb: -12,        // the voice at the edge of reception, relative to full signal
  hissDb: -40,             // the hiss under a full signal
  hissWeakDb: -28,         // the hiss at the edge of reception
  hissOpenDb: -22,         // the hiss with the squelch overridden and nothing received
  glideS: 0.08,            // level changes glide with this time constant (Lua sends 4 times a second at most)
}

// what the UI knows of the radios: the last message from Lua (the RADIO page reads it later, #99), and trouble here
export const RADIO = reactive({ msg: null, error: null })

let ctx = null, master = null, noise = null
let clip = null, clipLoading = null
const channels = {}   // receiver key ('com1') -> { input, voice, hiss, volume, src, stationId }

const dbToGain = db => Math.pow(10, db / 20)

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
  const ch = { input: ctx.createGain(), voice: ctx.createGain(), hiss: ctx.createGain(), volume: ctx.createGain(),
    src: null, stationId: null }
  const comp = ctx.createDynamicsCompressor()
  const c = AUDIO.compressor
  comp.threshold.value = c.threshold; comp.knee.value = c.knee; comp.ratio.value = c.ratio
  comp.attack.value = c.attack; comp.release.value = c.release
  band(ch.input).connect(comp); comp.connect(ch.voice); ch.voice.connect(ch.volume)
  band(noise).connect(ch.hiss); ch.hiss.connect(ch.volume)
  ch.voice.gain.value = 0; ch.hiss.gain.value = 0; ch.volume.gain.value = 0
  ch.volume.connect(master)
  return ch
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

function apply(msg) {
  if (!ctx || !msg) return
  glide(master.gain, Math.max(0, Number(msg.master) || 0))
  const rx = msg.rx || {}, heardBy = (msg.panel && msg.panel.rx) || {}
  for (const key in rx) {
    const r = rx[key]
    if (!heardBy[key]) { if (channels[key]) { stopSource(channels[key]); glide(channels[key].volume.gain, 0) } continue }
    const ch = channels[key] || (channels[key] = makeChannel())
    const st = r.station, s = st ? Math.max(0, Math.min(1, Number(r.signal) || 0)) : 0
    if (st && s > 0) {
      if (ch.stationId !== st.id) startSource(ch, st)
      glide(ch.voice.gain, dbToGain(AUDIO.voiceWeakDb * (1 - s)))
      glide(ch.hiss.gain, dbToGain(AUDIO.hissDb + (AUDIO.hissWeakDb - AUDIO.hissDb) * (1 - s)))
    } else {
      // nothing received: the squelch closes (silence), or overridden, the hiss alone
      if (ch.stationId) stopSource(ch)
      glide(ch.voice.gain, 0)
      glide(ch.hiss.gain, r.squelch ? dbToGain(AUDIO.hissOpenDb) : 0)
    }
    const v = Math.max(0, Math.min(1, Number(r.volume) || 0))
    glide(ch.volume.gain, v * v)   // (a volume knob's taper: half way is about a quarter of the power)
  }
}

// for tests (docs/TESTING.md): window.__bnfRadioInfo() through be:executeJS
window.__bnfRadioInfo = () => ({
  ctx: ctx ? ctx.state : "none", clip: clip ? clip.duration : null, error: RADIO.error,
  master: master ? master.gain.value : null,
  channels: Object.fromEntries(Object.entries(channels).map(([k, c]) => [k, { station: c.stationId, playing: !!c.src,
    voice: c.voice.gain.value, hiss: c.hiss.gain.value, volume: c.volume.gain.value }])),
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
    ctx = new AudioContext()
    window.__bnfRadioCtx = ctx
    if (ctx.state !== "running") ctx.resume()
    master = ctx.createGain(); master.gain.value = 0; master.connect(ctx.destination)
    // white noise, 2 s looped, shared by every channel's hiss
    const len = ctx.sampleRate * 2, buf = ctx.createBuffer(1, len, ctx.sampleRate), d = buf.getChannelData(0)
    for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1
    noise = ctx.createBufferSource(); noise.buffer = buf; noise.loop = true; noise.start()
    RADIO.error = null
    radioAudio(null)
    radio("get")   // (the state now, rather than at Lua's next resend)
    loadClip()
  } catch (e) { fail("starting", e) }
}

export function stopRadio() {
  if (!ctx) return
  try { ctx.close() } catch (e) { /* gone */ }
  if (window.__bnfRadioCtx === ctx) window.__bnfRadioCtx = null
  ctx = null
  for (const k in channels) delete channels[k]
}
