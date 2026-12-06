<!-- MFD page UTIL, as a real unit's utility page (docs/references/clock.md): the generic timer (a stopwatch counting
     up, or down from a set time and on up past zero), the flight timer (time airborne) and the departure time (the
     clock at lift-off, always game time). Lua keeps and counts them (clock.lua: game time, so they stop while paused);
     the softkeys (mfd.vue) start / stop / reset them. The wheel over the countdown's hours, minutes or seconds
     (data-unit: its seconds) sets that part, while the timer is stopped, as a real unit's HH:MM:SS fields. -->
<template>
  <div class="util">
    <h3>GENERIC TIMER</h3>
    <div class="row">
      <span class="big" :class="{ run: t.running, up: t.mode === 'down' && t.dir === 'up' }">
        <template v-if="settable"><span v-for="(p, i) in parts(t.t)" :key="i"><span v-if="i">:</span><span class="unit" :data-unit="p.unit"
          title="wheel: set">{{ p.text }}</span></span></template>
        <template v-else>{{ hms(t.t) }}</template>
      </span>
      <span class="mode">{{ t.dir === "down" ? "DOWN" : "UP" }}{{ t.running ? "" : " · stopped" }}</span>
    </div>
    <div v-if="t.mode === 'down'" class="row small"><span class="label">Countdown from</span>
      <b><span v-for="(p, i) in parts(t.set)" :key="i"><span v-if="i">:</span><span :class="{ unit: !t.running }"
        :data-unit="t.running ? null : p.unit">{{ p.text }}</span></span></b></div>
    <h3>FLIGHT</h3>
    <div class="row small"><span class="label">Flight timer</span>
      <b>{{ f.known ? hms(f.t) : "---" }}</b><span class="tag">{{ f.known ? (f.airborne ? "IN AIR" : "ON GROUND") : "" }}</span></div>
    <div class="row small"><span class="label">Departure time</span>
      <b>{{ dep ? dep.text : "--:--" }}</b><span class="tag">{{ dep ? dep.tag : "at lift-off" }}</span></div>
    <p v-if="!f.known" class="note">The flight timer needs the height above ground (BeamNG.Earth).</p>
    <p class="note">DOWN, stopped: the wheel over the hours, minutes or seconds sets them. Timers count game time: they stop while the game is paused.</p>
  </div>
</template>

<script setup>
import { computed } from "vue"
import { hms, clockText } from "../shared/common.js"

const props = defineProps({ state: { type: Object, default: null } })
const c = computed(() => (props.state && props.state.clock) || {})
const t = computed(() => c.value.timer || { t: 0, mode: "up", dir: "up", set: 0 })
const f = computed(() => c.value.flight || {})
const dep = computed(() => (c.value.dep && c.value.dep.sim != null ? clockText(props.state, { at: c.value.dep.sim }) : null))
// the countdown's time can be set: DOWN, stopped, not yet past zero
const settable = computed(() => t.value.mode === "down" && t.value.dir === "down" && !t.value.running)
// "1:02:03" as its hours, minutes and seconds, each with its size in seconds (what a wheel notch over it changes)
function parts(sec) {
  const v = Math.max(0, Math.floor(sec || 0)), p2 = x => String(x).padStart(2, "0")
  return [{ text: String(Math.floor(v / 3600)), unit: 3600 }, { text: p2(Math.floor(v / 60) % 60), unit: 60 }, { text: p2(v % 60), unit: 1 }]
}
</script>

<style scoped>
.util { font-size: 12px; }
h3 { margin: 0 0 4px; font-size: 13px; letter-spacing: .06em; }
h3:not(:first-child) { margin-top: 10px; }
.row { display: flex; align-items: baseline; gap: 8px; padding: 2px 4px; }
.big { font-size: 28px; font-weight: bold; font-variant-numeric: tabular-nums; color: var(--bnf-dim); }
.big.run { color: var(--bnf-text); }
.big.up { color: var(--bnf-warn); }
.unit { border-radius: 3px; padding: 0 1px; }
.unit[data-unit]:hover { background: var(--bnf-bug-bg); box-shadow: inset 0 -2px 0 var(--bnf-bug); }
.mode { color: var(--bnf-dim); }
.label { flex: 1; }
b { font-variant-numeric: tabular-nums; }
.tag { width: 72px; font-size: 10px; color: var(--bnf-dim); }
.note { color: var(--bnf-dim); margin: 8px 4px 0; line-height: 1.4; }
</style>
