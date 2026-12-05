<!-- MFD page FPL: the flight plan ('BeamNGFlightPlan', nav.lua): waypoints in order with each leg's desired track and
     distance, the active leg's waypoint marked with a magenta arrow, a cursor (click a row, or the wheel: mfd.vue).
     The box at the bottom adds a waypoint (airport ident / ICAO / IATA, or a lat / lon such as 39.57N 104.85W) before
     the cursor, or at the end when the cursor is on the empty last row. The softkeys (mfd.vue) act on the cursor. -->
<template>
  <div class="fpl">
    <div class="head"><span class="ident">WPT</span><span class="name" /><span class="dtk">DTK</span><span class="dis">DIS</span></div>
    <div v-for="(w, i) in wps" :key="i + w.ident" class="row"
      :class="{ cur: cursor === i, active: activeIndex === i + 1, past: activeIndex && i + 1 < activeIndex - 1 }"
      :title="w.name || ''" @click="emit('cursor', i)">
      <span class="arrow">{{ activeIndex === i + 1 ? "▶" : "" }}</span>
      <b class="ident">{{ w.ident }}</b>
      <span class="name">{{ w.name }}</span>
      <span class="dtk">{{ i > 0 ? brgText(w.legDtk) : "" }}</span>
      <span class="dis">{{ i > 0 ? nm(w.legDis) : "" }}</span>
    </div>
    <div class="row end" :class="{ cur: cursor === wps.length }" @click="emit('cursor', wps.length)">
      <span class="arrow" /><span class="name dim">{{ wps.length ? "end of plan" : "empty plan: add a waypoint below" }}</span>
      <span class="dis total">{{ wps.length > 1 ? nm(total) + " nm" : "" }}</span>
    </div>
    <div v-if="direct" class="direct">DTO {{ direct.ident }} active (off the plan)</div>
    <div class="code">
      <!-- v-bng-text-input: setCEFTyping on focus / blur, or the game keeps the keystrokes -->
      <input v-model="code" v-bng-text-input type="text" spellcheck="false"
        :placeholder="cursor < wps.length ? 'insert before ' + wps[cursor].ident + ': ident or lat lon' : 'add: ident or lat lon'"
        @keydown.enter="add">
    </div>
  </div>
</template>

<script setup>
import { ref, computed } from "vue"
import { vBngTextInput } from "@/common/directives"
import { arr, nm, brgText, fpl } from "./common.js"

const props = defineProps({
  plan: { type: Object, default: null },
  cursor: { type: Number, default: 0 },
})
const emit = defineEmits(["cursor"])

const wps = computed(() => arr(props.plan && props.plan.waypoints))
const activeIndex = computed(() => (props.plan && props.plan.activeIndex) || null)
const direct = computed(() => props.plan && props.plan.direct && !activeIndex.value ? props.plan.direct : null)
const total = computed(() => wps.value.reduce((t, w) => t + (w.legDis || 0), 0))

const code = ref("")
function add() {
  const c = code.value.trim()
  if (!c) return
  // Lua's index is 1-based: before the cursor's waypoint, or the end
  fpl("add", c, props.cursor < wps.value.length ? props.cursor + 1 : undefined)
  code.value = ""
}
</script>

<style scoped>
.fpl { display: flex; flex-direction: column; height: 100%; }
.head, .row { display: flex; gap: 6px; padding: 1px 4px; font-size: 12px; }
.head { color: var(--bnf-dim); font-size: 11px; letter-spacing: .06em; padding-left: 18px; }
.row { cursor: pointer; border-radius: 3px; }
.row:hover { background: var(--bnf-sel); }
.row.cur { background: var(--bnf-bug-bg); box-shadow: inset 0 0 0 1px var(--bnf-bug-line), inset 3px 0 0 var(--bnf-bug); }
.row.active { color: var(--bnf-dto); }
.row.past { opacity: .55; }
.arrow { width: 12px; color: var(--bnf-dto); }
.ident { width: 58px; overflow: hidden; }
.name { flex: 1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; opacity: .85; }
.dim { color: var(--bnf-dim); }
.dtk { width: 40px; text-align: right; }
.dis { width: 52px; text-align: right; }
.total { width: auto; color: var(--bnf-dim); }
.direct { color: var(--bnf-dto); font-size: 11px; margin-top: 4px; }
.code { display: flex; margin-top: auto; padding-top: 4px; }
.code input {
  flex: 1; min-width: 0; background: var(--bnf-btn); color: var(--bnf-text); border: 1px solid var(--bnf-line);
  border-radius: 3px; padding: 3px 6px; font-size: 12px; text-transform: uppercase;
}
</style>
