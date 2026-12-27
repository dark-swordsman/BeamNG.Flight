<!-- The AP panel: buttons for beamngFlight_core.ap(cmd, arg) (lua/ge/extensions/beamngFlight/autopilot.lua).
     `s` is the autopilot's part of the flight state (state.ap). A plane whose profile lacks the vertical modes (no
     profile: lateral only) or SPD (no throttle mapping) shows those buttons dimmed and says so in a line under the
     rows, pointing at the HELP page, before the pilot presses anything (#66; s.plane). The buttons still answer, with
     the reason in the message line. A vehicle whose controls the mod doesn't know gets every mode dimmed and a line saying
     so (s.plane.noControls). YD (the yaw damper, #4) sits next to AP: AP engages both, YD the yaw damper alone, YD
     pressed while on turns off both (autopilot.lua); dimmed for a plane whose profile has no yawSign. -->
<template>
  <div class="bnf-box bnf-ap">
    <div class="head">
      <span class="bnf-btn mode ap" :class="[s.engaged ? 'on' : s.pending ? 'pending' : '', { na: na('AP') }]" @click="ap('toggle')">AP</span>
      <span class="bnf-btn mode" :class="{ on: !!s.yd, na: na('YD') }"
        :title="na('YD') ? naTitle('YD') : 'yaw damper: damps the side-to-side wobble and coordinates turns, autopilot on or off (pressed while on: turns off the autopilot too)'"
        @click="ap('yd')">YD</span>
      <span class="bnf-btn mode" :class="{ on: on('NAV'), armed: armed('NAV'), na: na('NAV') }"
        title="follow the active leg (direct-to or flight plan); far from it, arms and takes over as the plane reaches it"
        @click="ap('nav')">NAV</span>
      <span class="profile">{{ s.engaged ? (s.profile || "") : (s.pending ? "engaging…" : "off" + (plane && plane.name ? " · " + plane.name : "")) }}</span>
    </div>
    <!-- one row: mode button, the bug in a pill (scroll wheel), the step button (one button split in two: the left half
         flips + / −, the right half steps the bug by its value; scroll on it to pick the step size), SYNC (or a gap
         the size of it), a second mode button that uses this bug (FLC on the SPD row; or a gap) -->
    <div v-for="r in ROWS" :key="r.label" class="row">
      <span class="bnf-btn mode" :class="{ on: on(r.label), na: na(r.label) }" :title="na(r.label) ? naTitle(r.label) : ''"
        @click="ap(r.cmd)">{{ r.label }}</span>
      <span class="pill" title="scroll to change by the step button's size (Shift: the biggest)"
        @wheel.prevent.stop="wheel($event, r)">{{ r.text() }}</span>
      <span class="stepper">
        <span class="bnf-btn sign" title="step direction" @click="sign[r.bug] = -sign[r.bug]">{{ sign[r.bug] > 0 ? "+" : "−" }}</span>
        <span class="bnf-btn step" title="click: step the bug; scroll: change the step size"
          @click="ap(r.bug, sign[r.bug] * stepOf(r))" @wheel.prevent.stop="stepWheel($event, r)">{{ stepOf(r) }}</span>
      </span>
      <span v-if="r.sync" class="bnf-btn sync" title="set to the current value" @click="ap(r.sync)">SYNC</span>
      <span v-else class="sync" />
      <span v-if="r.extra" class="bnf-btn mode" :class="{ on: on(r.extra.label), na: na(r.extra.label) }"
        :title="na(r.extra.label) ? naTitle(r.extra.label) : r.extra.title"
        @click="ap(r.extra.cmd)">{{ r.extra.label }}</span>
      <span v-else class="mode" />
    </div>
    <div v-if="hint" class="hint">{{ hint }} More: MFD HELP page.</div>
    <div v-if="s.msg" class="msg">{{ s.msg }}</div>
  </div>
</template>

<script setup>
import { reactive, computed } from "vue"
import { SETTINGS, KT, FT, FPM, num, ap, wheelStepper } from "../shared/common.js"

const props = defineProps({ ap: { type: Object, default: null } })
const s = computed(() => props.ap || {})

// what the plane's profile allows (autopilot.lua's look), known before engaging; null until the vehicle is a plane
const plane = computed(() => s.value.plane || null)
const VERTICAL = ["ALT", "VS", "FLC"]
function na(mode) {
  const p = plane.value
  return !!p && (!!p.noControls || (VERTICAL.includes(mode) && !p.vertical) || (mode === "SPD" && !p.spd)
    || (mode === "YD" && !p.yd))
}
function naTitle(mode) {
  if (plane.value && plane.value.noControls) return "the autopilot doesn't know this vehicle's controls"
  if (mode === "YD") return "no yaw damper for this plane: its profile has no yawSign"
  return mode === "SPD" ? "no SPD for this plane: its profile has no throttle mapping"
    : plane.value && !plane.value.generic ? "no vertical modes for this plane: its profile has no pitchSign"
    : "no vertical modes for this plane: it has no profile of its own"
}
const hint = computed(() => {
  const p = plane.value
  if (!p) return ""
  if (p.noControls) return "No autopilot: BeamNG.Flight doesn't know the controls of " + p.model + ". The instruments and the map work."
  // (generic: no profile of its own, the default's; else its own profile, which leaves pitchSign out)
  if (!p.vertical) return (p.generic ? "No profile for " + p.model : p.model + "'s profile has no pitchSign")
    + ": HDG and NAV only, no ALT, VS or FLC" + (p.spd ? "." : " (nor SPD).")
  if (!p.spd) return "No throttle mapping for " + p.model + ": no SPD."
  return ""
})

const ROWS = [
  { label: "SPD", cmd: "spd", bug: "spdBug", sync: "spdSync", steps: SETTINGS.buttonSteps.spd,
    text: () => num(s.value.spd) ? Math.round(s.value.spd * KT) + " kt" : "---",
    extra: { label: "FLC", cmd: "flc", title: "flight level change: climb or descend to the altitude bug holding this speed with pitch (set the altitude bug first)" } },
  { label: "HDG", cmd: "hdg", bug: "hdgBug", sync: "hdgSync", steps: SETTINGS.buttonSteps.hdg,
    text: () => num(s.value.hdg) ? String(Math.round(s.value.hdg) % 360).padStart(3, "0") + "°" : "---" },
  { label: "ALT", cmd: "alt", bug: "altBug", sync: "altSync", steps: SETTINGS.buttonSteps.alt,
    text: () => num(s.value.alt) ? Math.round(s.value.alt * FT) + " ft" : "---" },
  { label: "VS", cmd: "vs", bug: "vsBug", sync: null, steps: SETTINGS.buttonSteps.vs,
    text: () => {
      if (!num(s.value.vs)) return "---"
      const v = Math.round(s.value.vs * FPM / 10) * 10
      return (v > 0 ? "+" : "") + v + " fpm"
    } },
]

const sign = reactive({ spdBug: 1, hdgBug: 1, altBug: 1, vsBug: 1 })   // the +/- toggles
const stepIdx = reactive({ spdBug: 0, hdgBug: 0, altBug: 0, vsBug: 0 })  // which of the row's steps the button uses
const stepOf = r => r.steps[Math.min(stepIdx[r.bug], r.steps.length - 1)]
// scroll on the step button: up = the next bigger step, down = smaller (stops at the ends)
const stepWheels = {}
function stepWheel(e, r) {
  const n = (stepWheels[r.bug] || (stepWheels[r.bug] = wheelStepper()))(e)
  if (n) stepIdx[r.bug] = Math.max(0, Math.min(r.steps.length - 1, stepIdx[r.bug] + (n < 0 ? 1 : -1)))
}

function on(mode) {
  const a = s.value
  if (mode === "SPD") return !!a.at   // (the auto-throttle works with the AP off too)
  if (!(a.engaged || a.pending)) return false
  return mode === "HDG" || mode === "NAV" ? a.lat === mode : a.vert === mode
}
function armed(mode) {
  const a = s.value
  return !!(a.engaged || a.pending) && (a.latArmed === mode || a.vertArmed === mode)
}

// Scroll wheel on a bug's pill steps it by the size shown on the row's step button (up = more), so the wheel moves the
// bug as a real unit's knob clicks do (its altitude knob: 100 ft, or 1000 on the outer knob: docs/references/
// autopilot.md); scroll on the step button to change the size. Shift: the row's biggest step. Swallowed (.prevent
// .stop), so the game camera doesn't zoom too. (An accelerating 10 / 50 ft wheel made sweeping the altitude bug
// through the current altitude easy, and ALT captured values it only passed, 2026-12-06.)
const wheels = {}
function wheel(e, r) {
  const n = (wheels[r.bug] || (wheels[r.bug] = wheelStepper()))(e)
  const step = e.shiftKey ? r.steps[r.steps.length - 1] : stepOf(r)
  for (let i = 0; i < Math.abs(n); i++) ap(r.bug, (n < 0 ? 1 : -1) * step)
}
</script>

<style scoped>
.head { display: flex; align-items: center; gap: 8px; }
.profile { flex: 1; opacity: .8; font-size: 12px; }
.row { display: flex; align-items: center; gap: 4px; margin-top: 5px; white-space: nowrap; }
.mode { width: 48px; font-weight: bold; }
.mode.ap { width: 60px; }
.mode.on { background: var(--bnf-on); border-color: var(--bnf-on-line); color: var(--bnf-on-text); }
.mode.armed { border-color: var(--bnf-text, #fff); box-shadow: inset 0 0 0 1px var(--bnf-text, #fff); }
.mode.pending { background: var(--bnf-pending); color: var(--bnf-on-text); }
.pill {
  display: inline-block; width: 92px; box-sizing: border-box; text-align: center; border-radius: 11px; padding: 2px 6px;
  white-space: nowrap;   /* (one line: "+1000 fpm" wrapped at 84 px) */
  background: var(--bnf-bug-bg); border: 1px solid var(--bnf-bug-line); color: var(--bnf-bug); font-weight: bold;
  cursor: ns-resize;
}
.stepper { display: inline-flex; }
.stepper .sign { width: 24px; box-sizing: border-box; font-weight: bold; border-radius: 3px 0 0 3px; }
.stepper .step { width: 48px; box-sizing: border-box; border-radius: 0 3px 3px 0; border-left: none; }
.sync { display: inline-block; width: 46px; box-sizing: border-box; }
.msg { margin-top: 6px; font-size: 11px; opacity: .8; }
.mode.na { opacity: .45; }
.hint { margin-top: 6px; font-size: 11px; color: var(--bnf-warn); white-space: normal; }
</style>
