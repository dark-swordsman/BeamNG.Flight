<!-- The MFD (docs/feature-specs/nav-unit.md): a page bar on top, the page, five softkeys along the bottom, labelled per
     page. The scroll wheel is the knob: over the page bar it changes page, over a list it moves the selection, else it
     scrolls the page. It owns what the pages share: the page, the selected airport, the INFO record.
     `state` is the flight state, `apt` the last 'BeamNGFlightAirports' message (the nearest list). -->
<template>
  <div class="bnf-box bnf-mfd" @wheel.prevent.stop="wheel">
    <div ref="bar" class="bar">
      <span v-for="p in PAGES" :key="p" class="tab" :class="{ on: page === p }" @click="setPage(p)">{{ p }}</span>
      <span class="status" :class="{ warn: !!msg }">{{ msg || apt.reason || "" }}</span>
    </div>
    <div ref="body" class="body" :class="{ full: page === 'MAP' }">
      <MfdMap v-if="page === 'MAP'" :state="state" :range="SETTINGS.mapRangesNm[rangeAt]" :track-up="trackUp" :theme="theme"
        :show-all="!!apt.showAll" :plan="plan" />
      <MfdFpl v-else-if="page === 'FPL'" :plan="plan" :cursor="cursor" @cursor="cursor = $event" />
      <MfdNrst v-else-if="page === 'NRST'" :list="list" :dto="dto" :selected="selected" @select="sel = $event" @dto="directTo" />
      <MfdDto v-else-if="page === 'DTO'" ref="dtoPage" :dto="dto" @dto="directTo" />
      <MfdInfo v-else-if="page === 'INFO'" :info="info" :fields="fields" :dto="dto" />
    </div>
    <div class="softkeys">
      <span v-for="(k, i) in softkeys" :key="i" class="bnf-btn softkey" :class="{ on: k.on, off: !k.act }"
        :title="k.title || ''" @click="k.act && k.act()">{{ k.label || "" }}</span>
    </div>
  </div>
</template>

<script setup>
import { ref, shallowRef, computed, watch } from "vue"
import { useEvents } from "@/services/events"
import { SETTINGS, arr, airport, fpl, wheelStepper } from "./common.js"
import MfdNrst from "./mfdNrst.vue"
import MfdDto from "./mfdDto.vue"
import MfdInfo from "./mfdInfo.vue"
import MfdMap from "./mfdMap.vue"
import MfdFpl from "./mfdFpl.vue"

const props = defineProps({
  state: { type: Object, default: null },
  apt: { type: Object, default: () => ({}) },
  theme: { type: String, default: "night" },
})

const PAGES = ["MAP", "FPL", "NRST", "DTO", "INFO"]
const events = useEvents()
const page = ref("MAP")

// the map's range (an index into SETTINGS.mapRangesNm) and orientation, kept while on other pages
const rangeAt = ref(Math.max(0, SETTINGS.mapRangesNm.indexOf(SETTINGS.mapRangeNm)))
const trackUp = ref(SETTINGS.mapTrackUp)
function zoom(steps) { rangeAt.value = Math.max(0, Math.min(SETTINGS.mapRangesNm.length - 1, rangeAt.value + steps)) }

const fields = computed(() => (props.state && props.state.fields) || {})
const dto = computed(() => (props.state && props.state.dto) || null)
const list = computed(() => arr(props.apt.airports))

// the selected airport (an ident): picked on NRST, shown on INFO; the nearest until one is picked, and again once the
// picked one drops off the list
const sel = ref(null)
const selected = computed(() => sel.value && list.value.some(a => a.ident === sel.value) ? sel.value : (list.value[0] || {}).ident)

function directTo(code) { if (code) airport("dto", code) }

// the flight plan ('BeamNGFlightPlan', nav.lua) and the FPL page's cursor (0-based; = the length: the end row)
const plan = shallowRef(null)
events.on("BeamNGFlightPlan", p => { plan.value = p || null })
const cursor = ref(0)
const planLen = computed(() => arr(plan.value && plan.value.waypoints).length)
watch(planLen, n => { if (cursor.value > n) cursor.value = n })
// CLR asks for a second press within a few seconds, as real units confirm deleting a whole plan
const clearArmed = ref(false)
let clearTimer = null
function clearPlan() {
  if (!clearArmed.value) { clearArmed.value = true; clearTimeout(clearTimer); clearTimer = setTimeout(() => { clearArmed.value = false }, 3000); return }
  clearArmed.value = false
  fpl("clear")
}

// INFO: one airport in full, asked from Lua when the page opens or its airport changes
const infoCode = ref(null)
const info = shallowRef(null)
events.on("BeamNGFlightAirportInfo", data => { info.value = data || null; if (data && data.error) asked = null })
function showInfo(code) {
  if (!code) return
  infoCode.value = code
  page.value = "INFO"
}
let asked = null
watch([page, infoCode], ([p, code]) => {
  if (p !== "INFO") return
  const c = code || (dto.value && dto.value.ident) || selected.value
  if (!c) return
  infoCode.value = c
  if (c !== asked) { asked = c; airport("info", c) }
}, { immediate: true })

function setPage(p) {
  if (p === "INFO") infoCode.value = null   // (the page picks: direct-to target, else the selection)
  page.value = p
}

// a message from Lua (e.g. "no airport XYZ") comes with one list update; keep it up a few seconds
const msg = ref("")
let msgTimer = null
watch(() => props.apt, a => {
  if (!a || !a.msg) return
  msg.value = a.msg
  clearTimeout(msgTimer)
  msgTimer = setTimeout(() => { msg.value = "" }, SETTINGS.messageMs)
})
watch(info, i => { if (i && i.error) { msg.value = i.error; clearTimeout(msgTimer); msgTimer = setTimeout(() => { msg.value = "" }, SETTINGS.messageMs) } })

// softkeys: five slots, labelled per page; a key without act is blank / dim
const dtoPage = ref(null)
const softkeys = computed(() => {
  let keys = []
  const s = selected.value
  if (page.value === "MAP") {
    keys = [
      { label: "RNG −", title: "range in (wheel up over the map)", act: rangeAt.value > 0 && (() => zoom(-1)) },
      { label: "RNG +", title: "range out (wheel down over the map)", act: rangeAt.value < SETTINGS.mapRangesNm.length - 1 && (() => zoom(1)) },
      { label: trackUp.value ? "TRK UP" : "NORTH UP", title: "map orientation: track up / north up", act: () => { trackUp.value = !trackUp.value } },
      { label: "HELI", title: "show heliports too", on: !!props.apt.showAll, act: () => airport("showAll", !props.apt.showAll) },
    ]
  } else if (page.value === "FPL") {
    const c = cursor.value, n = planLen.value, onWp = c < n, lua = c + 1   // (Lua: 1-based)
    keys = [
      { label: "ACT LEG", title: "make the leg to the cursor's waypoint the active one", act: onWp && c > 0 && (() => fpl("activate", lua)) },
      { label: "DTO", title: "direct to the cursor's waypoint (the plan carries on after it)", act: onWp && (() => fpl("dto", lua)) },
      { label: "DEL", title: "remove the cursor's waypoint", act: onWp && (() => fpl("remove", lua)) },
      { label: "▲", title: "move the cursor's waypoint up", act: onWp && c > 0 && (() => { fpl("up", lua); cursor.value = c - 1 }) },
      { label: "▼", title: "move the cursor's waypoint down", act: onWp && c < n - 1 && (() => { fpl("down", lua); cursor.value = c + 1 }) },
      { label: "INV", title: "invert the plan", act: n > 1 && (() => fpl("invert")) },
      { label: clearArmed.value ? "SURE?" : "CLR", title: "clear the plan (press twice)", on: clearArmed.value, act: n > 0 && clearPlan },
    ]
  } else if (page.value === "NRST") {
    keys = [
      { label: "DTO", title: "direct to the selected airport", act: s && (() => directTo(s)) },
      { label: "INFO", title: "the selected airport's details", act: s && (() => showInfo(s)) },
      { label: "+FPL", title: "add the selected airport to the end of the flight plan", act: s && (() => fpl("add", s)) },
      { label: "HELI", title: "show heliports too", on: !!props.apt.showAll, act: () => airport("showAll", !props.apt.showAll) },
    ]
  } else if (page.value === "DTO") {
    const d = dto.value
    keys = [
      { label: "ENTER", title: "direct to the typed code", act: () => dtoPage.value && dtoPage.value.enter() },
      { label: "HDG", title: "set the heading bug to the bearing", act: d && (() => airport("hdg")) },
      { label: "INFO", title: "the target's details", act: d && (() => showInfo(d.ident)) },
      { label: "CLEAR", title: "clear direct-to", act: d && (() => airport("clear")) },
    ]
  } else if (page.value === "INFO") {
    const i = info.value
    keys = [
      { label: "DTO", title: "direct to this airport", act: i && i.ident && (() => directTo(i.ident)) },
      { label: "NRST", title: "back to the nearest list", act: () => setPage("NRST") },
    ]
  }
  while (keys.length < 5) keys.push({})
  return keys
})

// the wheel as the knob (swallowed, so the game camera doesn't zoom): one step per notch
const bar = ref(null), body = ref(null)
const notches = wheelStepper()
function wheel(e) {
  const onBar = bar.value && bar.value.contains(e.target)
  if (!onBar && page.value === "MAP") {   // range: wheel up / away zooms in
    const n = notches(e)
    if (n) zoom(Math.sign(n))
    return
  }
  if (!onBar && page.value === "FPL") {   // move the cursor (the last row is the empty "end of plan" one)
    const n = notches(e)
    if (n) cursor.value = Math.max(0, Math.min(planLen.value, cursor.value + n))
    return
  }
  if (!onBar && page.value !== "NRST") {   // scroll the page
    if (body.value) body.value.scrollTop += e.deltaMode === 1 ? e.deltaY * 40 : e.deltaY
    return
  }
  const n = notches(e)
  if (!n) return
  if (onBar) {
    const i = PAGES.indexOf(page.value) + Math.sign(n)   // (one page per event, however fast the spin)
    setPage(PAGES[(i + PAGES.length) % PAGES.length])
  } else {
    const l = list.value
    if (!l.length) return
    const at = l.findIndex(a => a.ident === selected.value)
    sel.value = l[Math.max(0, Math.min(l.length - 1, at + n))].ident
  }
}
</script>

<style scoped>
.bnf-mfd { display: flex; flex-direction: column; padding: 0; overflow: hidden; }
.bar { display: flex; align-items: center; gap: 2px; padding: 4px 6px; border-bottom: 1px solid var(--bnf-line); }
.tab { cursor: pointer; user-select: none; padding: 2px 8px; font-weight: bold; letter-spacing: .05em; border-radius: 3px; color: var(--bnf-dim); }
.tab.on { color: var(--bnf-text); background: var(--bnf-sel); box-shadow: inset 0 -2px 0 var(--bnf-bug); }
.status { flex: 1; text-align: right; font-size: 11px; color: var(--bnf-dim); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.status.warn { color: var(--bnf-warn); }
.body { flex: 1; min-height: 0; overflow: hidden; padding: 6px 8px; }
.body.full { padding: 0; }
.empty { height: 100%; display: flex; align-items: center; justify-content: center; color: var(--bnf-dim); }
.softkeys { display: flex; gap: 4px; padding: 4px 6px; border-top: 1px solid var(--bnf-line); }
.softkey { flex: 1; font-weight: bold; min-height: 1.3em; }
.softkey.off { cursor: default; opacity: .35; }
.softkey.on { background: var(--bnf-on); border-color: var(--bnf-on-line); color: var(--bnf-on-text); }
</style>
