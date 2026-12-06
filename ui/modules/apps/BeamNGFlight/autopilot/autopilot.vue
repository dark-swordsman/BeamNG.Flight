<!-- The AP panel: buttons for beamngFlight_core.ap(cmd, arg) (lua/ge/extensions/beamngFlight/autopilot.lua).
     `s` is the autopilot's part of the flight state (state.ap). -->
<template>
  <div class="bnf-box bnf-ap">
    <div class="head">
      <span class="bnf-btn mode ap" :class="s.engaged ? 'on' : s.pending ? 'pending' : ''" @click="ap('toggle')">AP</span>
      <span class="bnf-btn mode" :class="{ on: on('NAV') }" title="follow the active leg (direct-to or flight plan)" @click="ap('nav')">NAV</span>
      <span class="profile">{{ s.engaged ? (s.profile || "") : (s.pending ? "engaging…" : "off") }}</span>
    </div>
    <!-- one row: mode button, the bug in a pill (scroll wheel), a +/- toggle for the step buttons, the steps, SYNC (or
         a gap the size of it) -->
    <div v-for="r in ROWS" :key="r.label" class="row">
      <span class="bnf-btn mode" :class="{ on: on(r.label) }" @click="ap(r.cmd)">{{ r.label }}</span>
      <span class="pill" title="scroll to change: faster scrolling takes bigger steps (Shift: the biggest)"
        @wheel.prevent.stop="wheel($event, r)">{{ r.text() }}</span>
      <span class="bnf-btn sign" title="step direction" @click="sign[r.bug] = -sign[r.bug]">{{ sign[r.bug] > 0 ? "+" : "−" }}</span>
      <span v-for="n in r.steps" :key="n" class="bnf-btn step" @click="ap(r.bug, sign[r.bug] * n)">{{ n }}</span>
      <span v-if="r.sync" class="bnf-btn sync" title="set to the current value" @click="ap(r.sync)">SYNC</span>
      <span v-else class="sync" />
    </div>
    <div v-if="s.msg" class="msg">{{ s.msg }}</div>
  </div>
</template>

<script setup>
import { reactive, computed } from "vue"
import { SETTINGS, KT, FT, FPM, num, ap, wheelStepper } from "../shared/common.js"

const props = defineProps({ ap: { type: Object, default: null } })
const s = computed(() => props.ap || {})

const ROWS = [
  { label: "SPD", cmd: "spd", bug: "spdBug", sync: "spdSync", steps: SETTINGS.buttonSteps.spd, ladder: SETTINGS.wheelLadders.spd,
    text: () => num(s.value.spd) ? Math.round(s.value.spd * KT) + " kt" : "---" },
  { label: "HDG", cmd: "hdg", bug: "hdgBug", sync: "hdgSync", steps: SETTINGS.buttonSteps.hdg, ladder: SETTINGS.wheelLadders.hdg,
    text: () => num(s.value.hdg) ? String(Math.round(s.value.hdg) % 360).padStart(3, "0") + "°" : "---" },
  { label: "ALT", cmd: "alt", bug: "altBug", sync: "altSync", steps: SETTINGS.buttonSteps.alt, ladder: SETTINGS.wheelLadders.alt,
    text: () => num(s.value.alt) ? Math.round(s.value.alt * FT) + " ft" : "---" },
  { label: "VS", cmd: "vs", bug: "vsBug", sync: null, steps: SETTINGS.buttonSteps.vs, ladder: SETTINGS.wheelLadders.vs,
    text: () => {
      if (!num(s.value.vs)) return "---"
      const v = Math.round(s.value.vs * FPM / 10) * 10
      return (v > 0 ? "+" : "") + v + " fpm"
    } },
]

const sign = reactive({ spdBug: 1, hdgBug: 1, altBug: 1, vsBug: 1 })   // the +/- toggles

function on(mode) {
  const a = s.value
  if (!(a.engaged || a.pending)) return false
  if (mode === "SPD") return !!a.at
  return mode === "HDG" || mode === "NAV" ? a.lat === mode : a.vert === mode
}

// Scroll wheel on a bug's pill steps it, up = more, along the row's ladder (smallest step first): wheelFastRun notches
// in a row, each within wheelSlowMs of the last, climb one rung; a notch after a gap of wheelSlowMs or more steps one
// rung down first, and after wheelResetMs it starts at the bottom again. Shift: the top rung. Swallowed (.prevent
// .stop), so the game camera doesn't zoom too.
const wheels = {}   // per bug: { notches, rung, run, last }
function wheel(e, r) {
  const ladder = r.ladder
  const w = wheels[r.bug] || (wheels[r.bug] = { notches: wheelStepper(), rung: 0, run: 0, last: 0 })
  const n = w.notches(e)
  for (let i = 0; i < Math.abs(n); i++) {
    const dir = n < 0 ? 1 : -1
    const now = Date.now(), gap = now - w.last
    w.last = now
    if (gap >= SETTINGS.wheelResetMs) { w.rung = 0; w.run = 0 }
    else if (gap >= SETTINGS.wheelSlowMs) { w.rung = Math.max(0, w.rung - 1); w.run = 0 }
    else if (++w.run >= SETTINGS.wheelFastRun && w.rung < ladder.length - 1) { w.rung++; w.run = 0 }
    ap(r.bug, dir * (e.shiftKey ? ladder[ladder.length - 1] : ladder[w.rung]))
  }
}
</script>

<style scoped>
.head { display: flex; align-items: center; gap: 8px; }
.profile { flex: 1; opacity: .8; font-size: 12px; }
.row { display: flex; align-items: center; gap: 4px; margin-top: 5px; }
.mode { width: 48px; font-weight: bold; }
.mode.ap { width: 60px; }
.mode.on { background: var(--bnf-on); border-color: var(--bnf-on-line); color: var(--bnf-on-text); }
.mode.pending { background: var(--bnf-pending); color: var(--bnf-on-text); }
.pill {
  display: inline-block; width: 84px; box-sizing: border-box; text-align: center; border-radius: 11px; padding: 2px 8px;
  background: var(--bnf-bug-bg); border: 1px solid var(--bnf-bug-line); color: var(--bnf-bug); font-weight: bold;
  cursor: ns-resize;
}
.sign { width: 26px; font-weight: bold; }
.step { min-width: 40px; box-sizing: border-box; }
.sync { display: inline-block; width: 46px; box-sizing: border-box; }
.msg { margin-top: 6px; font-size: 11px; opacity: .8; }
</style>
