<!-- MFD page RADIO (#99, first part): COM 1, the way a panel COM radio works (docs/references/radios.md, "Receivers,
     audio panels and stations"; docs/feature-specs/radio.md). You listen and talk on the ACTIVE frequency; you set the
     next one in STANDBY and swap the two (the ⇄ key), so a frequency being dialled is never on the air.
     Set standby by the wheel over it (left of the point: MHz, right: 25 kHz steps, a real unit's two knobs), or type it.
     Under them: what the radio hears on the active frequency, the volume, the squelch, and whether others can hear you
     (push to talk needs a Flight server: SYS, NETWORK).
     Lua keeps the radio (radio.lua); `radio` is its last message ('BeamNGFlightRadio'), `net` the flight network's
     state (net.lua M.ui). -->
<template>
  <div class="radio">
    <div v-if="!com" class="dim">waiting for the radio…</div>
    <template v-else>
      <div class="com">
        <span class="name">COM 1</span>
        <span class="freq active" :class="{ tx: radio.ptt }"><i>ACTIVE</i><b>{{ mhz(com.active) }}</b></span>
        <span class="bnf-btn swap" title="swap active and standby" @click="command('swap')">⇄</span>
        <span class="freq standby" title="wheel: left of the point MHz, right of it 25 kHz steps"><i>STANDBY</i><b><span
          class="big" @wheel.prevent.stop="dial($event, 1000)">{{ mhz(com.standby).slice(0, 3) }}</span>.<span
          class="small" @wheel.prevent.stop="dial($event, 25)">{{ mhz(com.standby).slice(4) }}</span></b></span>
      </div>
      <div class="row">
        <span class="label">Set standby</span>
        <input v-model="typed" v-bng-text-input class="entry" type="text" maxlength="7" placeholder="118.000 - 136.975"
          spellcheck="false" @keydown.enter="enter">
        <span class="bnf-btn set" title="put it in standby" @click="enter">SET</span>
      </div>
      <div class="row">
        <span class="label">Hearing</span>
        <span class="value heard" :class="{ none: !com.station }">{{ hearing }}</span>
      </div>
      <div class="row">
        <span class="label">Volume</span>
        <span class="bnf-btn vol-down" @click="volume(-1)">−</span>
        <span class="pill vol" title="wheel: volume" @wheel.prevent.stop="volWheel">{{ Math.round(com.volume * 100) }} %</span>
        <span class="bnf-btn vol-up" @click="volume(1)">+</span>
      </div>
      <div class="row">
        <span class="label">Squelch</span>
        <span class="bnf-btn sq" :class="{ on: com.squelch }" title="open: you also hear the static and signals too weak for automatic"
          @click="command('squelch', !com.squelch)">{{ com.squelch ? "OPEN" : "AUTO" }}</span>
      </div>
      <div class="row">
        <span class="label">Talking</span>
        <span class="value talk" :class="{ tx: radio.ptt, bad: talk.bad, none: !radio.ptt && !talk.ok }">{{ talk.text }}</span>
      </div>
      <p v-if="radio.off" class="note warn">The radio is turned off: SYS, DEBUG, Radio.</p>
      <p class="note">Hold push to talk to transmit on the active frequency (set its key in Options → Controls: "Push to talk
        (COM)"). INFO lists each airport's frequencies: click one to put it in standby.</p>
    </template>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from "vue"
import { vBngTextInput } from "@/common/directives"
import { num, radio as command, wheelStepper } from "../shared/common.js"

const props = defineProps({
  radio: { type: Object, default: null },
  net: { type: Object, default: null },
})
onMounted(() => command("get"))   // (the state now, not at Lua's next resend)

const com = computed(() => (props.radio && props.radio.rx && props.radio.rx.com1) || null)
const mhz = khz => num(khz) ? (khz / 1000).toFixed(3) : "---.---"

const VOLUME_STEP = 0.05
const MHZ_MIN = 118, MHZ_COUNT = 19   // 118-136

const typed = ref("")
function enter() {
  const v = typed.value.trim().replace(",", ".")
  if (!v) return
  command("standby", v)   // (Lua refuses one outside the band, in the MFD's message line)
  typed.value = ""
}

// one step of a knob: MHz (1000) or 25 kHz, each wrapping round without touching the other, as a real unit's do
const wheels = {}
function dial(e, step) {
  const n = -(wheels[step] || (wheels[step] = wheelStepper()))(e)   // (wheel up: higher)
  if (!n) return
  const mod = (a, b) => ((a % b) + b) % b
  const m = Math.floor(com.value.standby / 1000), k = com.value.standby % 1000
  command("standby", step === 1000
    ? (MHZ_MIN + mod(m - MHZ_MIN + n, MHZ_COUNT)) * 1000 + k
    : m * 1000 + mod(Math.round(k / 25) + n, 40) * 25)
}
function volume(n) { command("volume", Math.max(0, Math.min(1, Math.round((com.value.volume + n * VOLUME_STEP) * 100) / 100))) }
const volStep = wheelStepper()
function volWheel(e) { const n = volStep(e); if (n) volume(-n) }

const hearing = computed(() => {
  const st = com.value.station
  if (props.radio.ptt) return "transmitting"
  return st ? st.label + (st.name && st.name !== st.label ? " · " + st.name : "") + (com.value.signal < 0.3 ? " (weak)" : "") : "nothing on this frequency here"
})
const talk = computed(() => {
  const n = props.net
  if (!n || n.state !== "ok") return { text: "no one to hear you: join a server on SYS, NETWORK", bad: !!n && n.state === "error" }
  if (n.voice && n.voice.state === "error") return { text: "microphone: " + (n.voice.reason || "error"), bad: true }
  return { text: props.radio.ptt ? "on the air" : "ready", ok: true }
})
defineExpose({ enter })
</script>

<style scoped>
.radio { font-size: 13px; }
.com { display: flex; align-items: flex-end; gap: 12px; margin: 2px 4px 12px; }
.name { font-weight: bold; padding-bottom: 5px; }
.freq { display: flex; flex-direction: column; }
.freq b { font-size: 26px; line-height: 1.15; font-variant-numeric: tabular-nums; }
i { font-style: normal; font-size: 11px; letter-spacing: .08em; color: var(--bnf-dim); }
.standby b { color: var(--bnf-bug); }
.standby .big, .standby .small { border-radius: 3px; cursor: ns-resize; }
.standby .big:hover, .standby .small:hover { background: var(--bnf-sel); }
.freq.tx b, .talk.tx { color: var(--bnf-warn); }
.swap { font-size: 18px; padding: 2px 10px; margin-bottom: 3px; }
.row { display: flex; align-items: center; gap: 6px; padding: 3px 4px; }
.label { width: 7em; color: var(--bnf-dim); }
.value { font-weight: bold; flex: 1; }
.value.none { color: var(--bnf-dim); font-weight: normal; }
.value.bad, .note.warn { color: var(--bnf-warn); }
.pill { min-width: 4em; text-align: center; font-weight: bold; color: var(--bnf-bug); background: var(--bnf-bug-bg);
  border: 1px solid var(--bnf-bug-line); border-radius: 10px; padding: 1px 8px; cursor: ns-resize; }
.row .bnf-btn { min-width: 2em; font-weight: bold; }
.sq.on { background: var(--bnf-on); border-color: var(--bnf-on-line); color: var(--bnf-on-text); }
.entry {
  width: 11em; box-sizing: border-box; font: bold 13px sans-serif; padding: 2px 6px; border-radius: 3px;
  background: var(--bnf-btn); color: var(--bnf-text); border: 1px solid var(--bnf-line); outline: none;
}
.entry:focus { border-color: var(--bnf-bug-line); }
.note { color: var(--bnf-dim); font-size: 12px; margin: 8px 4px 0; line-height: 1.4; }
</style>
