<!-- MFD page FPL: the flight plan ('BeamNGFlightPlan', nav.lua): waypoints in order with each leg's desired track and
     distance, the active leg's waypoint marked with a magenta arrow, a cursor (click a row, or the wheel: mfd.vue).
     The box at the bottom adds a waypoint (airport ident / ICAO / IATA, or a lat / lon such as 39.57N 104.85W) before
     the cursor, or at the end when the cursor is on the empty last row. The softkeys (mfd.vue) act on the cursor.
     A long plan scrolls (wheel or scrollbar), and the list follows the cursor so it's always in view. -->
<template>
  <div class="fpl">
    <div class="head"><span class="ident">WPT</span><span class="name" /><span class="dtk">DTK</span><span class="dis">DIS</span></div>
    <div ref="list" class="list">
    <div v-for="(w, i) in wps" :key="i + w.ident" class="row"
      :class="{ cur: cursor === i, active: activeIndex === i + 1, from: legFrom === i + 1, legTo: legFrom && activeIndex === i + 1,
                past: activeIndex && i + 1 < activeIndex - 1 }"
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
import { ref, computed, watch, nextTick, onMounted } from "vue"
import { vBngTextInput } from "@/common/directives"
import { arr, nm, brgText, fpl } from "../shared/common.js"

const props = defineProps({
  plan: { type: Object, default: null },
  cursor: { type: Number, default: 0 },
})
const emit = defineEmits(["cursor"])

const wps = computed(() => arr(props.plan && props.plan.waypoints))
const activeIndex = computed(() => (props.plan && props.plan.activeIndex) || null)
const direct = computed(() => props.plan && props.plan.direct && !activeIndex.value ? props.plan.direct : null)
// the active leg's start (1-based) for the bracket joining it to the active waypoint, as real units draw the active leg;
// none on a direct-to (it starts at the plane, not a plan waypoint)
const legFrom = computed(() => activeIndex.value > 1 && !(props.plan && props.plan.direct) ? activeIndex.value - 1 : null)
const total = computed(() => wps.value.reduce((t, w) => t + (w.legDis || 0), 0))

// keep the cursor's row in view (the wheel moves the cursor: mfd.vue), one row of context above / below when there is one
const list = ref(null)
function follow() {
  nextTick(() => {
    const el = list.value
    const row = el && el.children[props.cursor]
    if (!row) return
    const h = row.offsetHeight
    const top = row.offsetTop - el.offsetTop - h, bottom = row.offsetTop - el.offsetTop + 2 * h
    if (top < el.scrollTop) el.scrollTop = Math.max(0, top)
    else if (bottom > el.scrollTop + el.clientHeight) el.scrollTop = bottom - el.clientHeight
  })
}
watch(() => [props.cursor, wps.value.length], follow)
onMounted(follow)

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
.list { flex: 1; min-height: 0; overflow-y: auto; }
.head, .row { display: flex; gap: 6px; padding: 1px 4px; font-size: 12px; }
.head { color: var(--bnf-dim); font-size: 11px; letter-spacing: .06em; padding-left: 18px; }
.row { cursor: pointer; border-radius: 3px; }
.row:hover { background: var(--bnf-sel); }
.row.cur { background: var(--bnf-bug-bg); box-shadow: inset 0 0 0 1px var(--bnf-bug-line), inset 3px 0 0 var(--bnf-bug); }
.row.active { color: var(--bnf-dto); }
.row.past { opacity: .55; }
.arrow { width: 12px; color: var(--bnf-dto); position: relative; }
/* the active leg's bracket: down from the middle of its start row, into the arrow on the active row */
.row.from .arrow::after, .row.legTo .arrow::before {
  content: ""; position: absolute; left: 3px; width: 5px; border: 0 solid var(--bnf-dto); border-left-width: 2px;
}
.row.from .arrow::after { top: 50%; bottom: -2px; border-top-width: 2px; }
.row.legTo .arrow::before { top: -1px; height: 50%; }
.row.legTo .arrow { text-indent: 5px; font-size: 10px; line-height: inherit; }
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
