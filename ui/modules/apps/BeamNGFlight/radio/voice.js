// Other players' voice on the radio (#155, docs/feature-specs/network.md "Voice"): their frames, made into sound on
// the receiver that hears them.
//
// How it works, in plain words:
// - Frames come from Lua ('BeamNGFlightVoice', net.lua) as each game frame passes: 20 ms of a talker's speech each,
//   with the talker's id and a sequence number. Codec 1 is mu-law (G.711), 8 kHz, one byte a sample, decoded here by
//   a table.
// - Who hears whom is the radio's call (radio.lua, line of sight): a receiver playing station "player:<id>" plays
//   that talker's frames, into the same chain as any station (band, compressor, weak-signal effects), so a weak
//   player sounds like a weak station. Frames for a talker no receiver hears yet wait up to VOICE.waitS: the first
//   words arrive just before reception has caught up with them.
// - Jitter buffer: frames don't arrive evenly (the network, the game's frames), so a talk starts VOICE.jitterS late
//   and each frame is placed by its sequence number from there: a lost frame leaves 20 ms of silence, a late one
//   (its time already gone) starts the buffer over, VOICE.jitterS from now.

const VOICE = {
  rate: 8000,          // mu-law's sample rate
  frameS: 0.02,        // one frame's sound
  jitterS: 0.08,       // a talk starts this late, to ride out uneven arrival (LAN: the game's frames; measure online, #148)
  waitS: 0.5,          // frames for a talker no receiver hears yet are kept this long
  newTalkS: 0.3,       // quiet this long after the last frame: the next frame starts a new talk
  maxAheadS: 1,        // a frame placed further ahead than this: its sequence jumped, start over
}

// mu-law byte -> sample (-1..1), G.711
const ULAW = new Float32Array(256)
for (let i = 0; i < 256; i++) {
  const u = ~i & 0xff, s = (((u & 0x0f) << 3) + 0x84) << ((u >> 4) & 7)
  ULAW[i] = ((u & 0x80) ? 0x84 - s : s - 0x84) / 32768
}

// talker id -> frames waiting for a receiver: [{ seq, pcm (Float32Array), at (audio time it came) }]
const waiting = new Map()
// what the UI has had: frames, lost (gaps in sequence), late (came after their time), and the last talk's delay
export const VOICE_STATS = { frames: 0, lost: 0, late: 0, restarts: 0, unknownCodec: 0 }

function decode(f) {
  if (Number(f.codec) !== 1 || typeof f.d !== "string") { VOICE_STATS.unknownCodec++; return null }
  let bytes
  if (Uint8Array.fromBase64) bytes = Uint8Array.fromBase64(f.d)
  else { const s = atob(f.d); bytes = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) bytes[i] = s.charCodeAt(i) }
  const pcm = new Float32Array(bytes.length)
  for (let i = 0; i < bytes.length; i++) pcm[i] = ULAW[bytes[i]]
  return pcm
}

// the 'BeamNGFlightVoice' event's frames, kept by talker until a receiver plays them
export function voiceIn(ctx, msg) {
  const now = ctx.currentTime
  for (const f of (msg && Array.isArray(msg.frames)) ? msg.frames : []) {
    const pcm = decode(f)
    if (!pcm) continue
    VOICE_STATS.frames++
    const id = String(f.id)
    let list = waiting.get(id)
    if (!list) waiting.set(id, list = [])
    list.push({ seq: Number(f.seq) || 0, pcm, at: now })
  }
  for (const [id, list] of waiting) {   // (forget what no receiver took in time)
    while (list.length && now - list[0].at > VOICE.waitS) list.shift()
    if (!list.length) waiting.delete(id)
  }
}

// play what has come for the talker this channel hears (ch.stationId "player:<id>"), into ch.input. Each frame goes
// to one channel: LATER: two receivers on one frequency (COM 2, #99) both hearing a talker need a copy each.
export function voicePlay(ctx, ch) {
  const m = /^player:(.+)$/.exec(ch.stationId || "")
  const list = m && ch.receiving && waiting.get(m[1])
  if (!list || !list.length) return
  waiting.delete(m[1])
  const now = ctx.currentTime
  let t = ch.talk
  for (const f of list) {
    // a new talk (another talker, or quiet for a while): the jitter buffer starts from here (#160: from the first
    // frame's arrival instead would save the ~90 ms it waited for reception)
    if (!t || t.id !== m[1] || now > t.end + VOICE.newTalkS) {
      t = ch.talk = { id: m[1], seq0: f.seq, base: now + VOICE.jitterS, end: 0, next: f.seq }
    }
    const gap = (f.seq - t.next + 0x10000) & 0xffff
    if (gap > 0 && gap < 0x8000) VOICE_STATS.lost += gap
    else if (gap >= 0x8000) continue   // (older than one already played: a duplicate or very late)
    let at = t.base + (((f.seq - t.seq0 + 0x10000) & 0xffff) * VOICE.frameS)
    if (at < now || at > now + VOICE.maxAheadS) {   // (late, or the sequence jumped: start over from here)
      VOICE_STATS.restarts++
      if (at < now) VOICE_STATS.late++
      t.seq0 = f.seq; t.base = at = now + VOICE.jitterS
    }
    const buf = ctx.createBuffer(1, f.pcm.length, VOICE.rate)
    buf.copyToChannel(f.pcm, 0)
    const src = ctx.createBufferSource()
    src.buffer = buf
    src.connect(ch.input)
    src.start(at)
    src.onended = () => { ch.srcs = ch.srcs.filter(x => x !== src); src.disconnect() }
    ch.srcs.push(src)
    t.next = (f.seq + 1) & 0xffff
    t.end = Math.max(t.end, at + f.pcm.length / VOICE.rate)
    VOICE_STATS.delayS = at - f.at + (ctx.outputLatency || ctx.baseLatency || 0)   // came -> heard
  }
}
