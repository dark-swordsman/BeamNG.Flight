<!-- The MFD (docs/feature-specs/nav-unit.md): a page bar on top, the data bar under it (four fields picked on SYS
     SETUP, and the clock: as real units' navigation data bar, docs/references/clock.md), the page, five softkeys along
     the bottom, labelled per page. The scroll wheel is the knob: over the page bar it changes page, over a list it moves the selection, else it
     scrolls the page. It owns what the pages share: the page, the selected airport, the INFO record.
     `state` is the flight state, `apt` the last 'BeamNGFlightAirports' message (the nearest list). -->
<template>
  <div class="bnf-box bnf-mfd" @wheel.prevent.stop="wheel">
    <div ref="bar" class="bar">
      <span v-for="p in PAGES" :key="p" class="tab" :class="{ on: page === p }" @click="setPage(p)">{{ p }}</span>
      <span class="minimize" :title="folded ? 'unfold: show the page and softkeys' : 'fold: keep only the page bar and data bar'" @click="fold(!folded)">{{ folded ? "+" : "–" }}</span>
    </div>
    <div class="data">
      <span v-for="(d, i) in dataBar" :key="i" class="field" :title="d.desc"><span class="dl">{{ d.label }}</span><b>{{ d.text }}</b></span>
      <span class="clock" :title="clockTitle"><b>{{ clock.text }}</b><span class="dl">{{ clock.tag }}</span></span>
    </div>
    <div v-show="!folded" ref="body" class="body" :class="{ full: page === 'MAP' }">
      <MfdMap v-if="page === 'MAP'" :state="state" :range="SETTINGS.mapRangesNm[rangeAt]" :track-up="trackUp" :theme="theme"
        :show-all="!!apt.showAll" :plan="plan" :pick="pick" :layers="layers" @pick="setPick" />
      <MfdFpl v-else-if="page === 'FPL'" :plan="plan" :cursor="cursor" @cursor="cursor = $event" />
      <MfdPlans v-else-if="page === 'PLANS'" ref="plansPage" :plans="plans" :cursor="planCur" :default-name="defaultName"
        @cursor="planCur = $event" @save="savePlan" />
      <MfdNrst v-else-if="page === 'NRST'" :list="list" :dto="dto" :selected="selected" @select="sel = $event" @dto="directTo" />
      <MfdDto v-else-if="page === 'DTO'" ref="dtoPage" :dto="dto" @dto="directTo" />
      <MfdInfo v-else-if="page === 'INFO'" :info="info" :fields="fields" :dto="dto" />
      <MfdRadio v-else-if="page === 'RADIO'" :radio="radioState" :net="state && state.net" />
      <MfdUtil v-else-if="page === 'UTIL'" :state="state" />
      <MfdSys v-else-if="page === 'SYS'" ref="sysPage" :state="state" :view="sysView" :cursor="sysCur" @cursor="sysCur = $event" />
      <MfdHelp v-else-if="page === 'HELP'" />
    </div>
    <!-- what a command was refused for, or why there are no airports: a line of its own, only while there's something to say
         (ten tabs leave no room for it in the page bar) -->
    <div v-if="msg || apt.reason" class="status" :class="{ warn: !!msg }">{{ msg || apt.reason }}</div>
    <div v-show="!folded" class="softkeys">
      <span v-for="(k, i) in softkeys" :key="i" class="bnf-btn softkey" :class="{ on: k.on, off: !k.act }"
        :title="k.title || ''" @click="k.act && k.act()">{{ k.label || "" }}</span>
    </div>
  </div>
</template>

<script setup>
import { ref, shallowRef, computed, watch, reactive } from "vue"
import { useEvents } from "@/services/events"
import { SETTINGS, USER_SETTINGS, DATA_FIELDS, arr, distance, airport, fpl, setting, timer, clockText, wheelStepper } from "../shared/common.js"
import { LAYOUT, saveLayout } from "../shared/layout.js"
import MfdNrst from "./nrst.vue"
import MfdDto from "./dto.vue"
import MfdInfo from "./info.vue"
import MfdMap from "./map.vue"
import MfdFpl from "./fpl.vue"
import MfdPlans from "./plans.vue"
import MfdSys from "./sys.vue"
import MfdUtil from "./util.vue"
import MfdRadio from "./radio.vue"
import MfdHelp from "./help.vue"

const props = defineProps({
  state: { type: Object, default: null },
  apt: { type: Object, default: () => ({}) },
  theme: { type: String, default: "night" },
})

// Folding (ours, not a real unit's: less on screen when the MFD isn't needed): the button at the page bar's right end
// folds the MFD to its page bar and data bar, the page and softkeys go (the map keeps its state underneath); + or a
// click on a page tab unfolds it. Kept in the layout (shared/layout.js, fold). Hiding it completely: the dock's MFD tab.
const folded = computed(() => !!(LAYOUT.items.mfd && LAYOUT.items.mfd.fold))
function fold(on) { LAYOUT.items.mfd.fold = on; saveLayout() }

const PAGES = ["MAP", "FPL", "PLANS", "NRST", "DTO", "INFO", "RADIO", "UTIL", "SYS", "HELP"]
const events = useEvents()
const page = ref("MAP")
// the radios (radio.lua), for the RADIO page; its sound is radio/radio.js, fed by the same message in app.vue
const radioState = shallowRef(null)
events.on("BeamNGFlightRadio", m => { radioState.value = m || null })

// the map's range (an index into SETTINGS.mapRangesNm) and orientation, kept while on other pages
const rangeAt = ref(Math.max(0, SETTINGS.mapRangesNm.indexOf(SETTINGS.mapRangeNm)))
const trackUp = ref(SETTINGS.mapTrackUp)
// the map's layers (map.vue): base map, terrain shading, track vector look-ahead; set from the MAP softkey's menu
// (mapMenu), as a real unit's map softkey opens a row of layer keys with BACK at the end
const layers = reactive({ base: SETTINGS.mapBase, terrain: SETTINGS.mapTerrain, trackS: SETTINGS.mapTrackVectorS })
const mapMenu = ref(false)
watch(page, () => { mapMenu.value = false })
function trackText(s) { return !s ? "OFF" : s < 60 ? s + "S" : s / 60 + "M" }
function nextTrack() {
  const st = SETTINGS.mapTrackVectorSteps, i = st.indexOf(layers.trackS)
  layers.trackS = st[(i + 1) % st.length]
}
function zoom(steps) { rangeAt.value = Math.max(0, Math.min(SETTINGS.mapRangesNm.length - 1, rangeAt.value + steps)) }

const fields = computed(() => (props.state && props.state.fields) || {})
const dto = computed(() => (props.state && props.state.dto) || null)
const list = computed(() => arr(props.apt.airports))

// the selected airport (an ident): picked on NRST, shown on INFO; the nearest until one is picked, and again once the
// picked one drops off the list
const sel = ref(null)
const selected = computed(() => sel.value && list.value.some(a => a.ident === sel.value) ? sel.value : (list.value[0] || {}).ident)

function directTo(code) { if (code) airport("dto", code) }

// the data bar: SETTINGS.dataField1..4 (an unknown name shows as ---) and the clock
const dataBar = computed(() => [1, 2, 3, 4].map(n => {
  const k = SETTINGS["dataField" + n], d = DATA_FIELDS[k]
  return { label: k, desc: d ? d.desc : "", text: d ? d.text(props.state, plan.value) : "---" }
}))
const clock = computed(() => clockText(props.state, { withSec: true }))
const clockTitle = computed(() => (SETTINGS.clockReal ? "real time" : "game time") +
  (clock.value.tag.includes("STOP") ? ": the game's clock is stopped" : "") + " (SYS SETUP: format, game / real time)")

// the flight plan ('BeamNGFlightPlan', nav.lua) and the FPL page's cursor (0-based; = the length: the end row)
const plan = shallowRef(null)
events.on("BeamNGFlightPlan", p => { plan.value = p || null })
const cursor = ref(0)
const planLen = computed(() => arr(plan.value && plan.value.waypoints).length)
watch(planLen, n => { if (cursor.value > n) cursor.value = n })
// what the map's pointer picked (map.vue): the MAP softkeys act on it. A plan waypoint also moves the FPL cursor to
// it, so INS and the FPL page agree. Dropped once acted on, and when a picked plan waypoint leaves the plan.
const pick = shallowRef(null)
function planIndex(p) {   // 1-based, as Lua counts; null when it's not in the plan
  const i = arr(plan.value && plan.value.waypoints).findIndex(w => w.ident === p.ident)
  return i < 0 ? null : i + 1
}
function setPick(p) {
  pick.value = p
  if (p && p.kind === "plan") { const i = planIndex(p); if (i) cursor.value = i - 1 }
}
watch(plan, () => { if (pick.value && pick.value.kind === "plan" && !planIndex(pick.value)) pick.value = null })
function picked(fn) { return () => { fn(); pick.value = null } }
// where INS puts a map pick: into the leg it lengthens least, from the active leg on (a click on the map means "on
// the way", not "before the FPL cursor", which sits on another page). 1-based position for Lua, and the leg's ends.
function insertAt(p) {
  const w = arr(plan.value && plan.value.waypoints)
  const act = plan.value && plan.value.activeIndex
  let best = null
  for (let i = Math.max(1, (act || 1) - 1); i < w.length; i++) {
    const a = w[i - 1], b = w[i]
    const cost = distance(a.lat, a.lon, p.lat, p.lon) + distance(p.lat, p.lon, b.lat, b.lon) - distance(a.lat, a.lon, b.lat, b.lon)
    if (!best || cost < best.cost) best = { cost, at: i + 1, after: a.ident, before: b.ident }
  }
  return best
}
// delete waypoint i (1-based): the cursor lands on the one after it, or the one before when it was the last (not on
// the empty end row)
function del(i) {
  fpl("remove", i)
  cursor.value = Math.max(0, i < planLen.value ? i - 1 : i - 2)
}
// how Lua finds the pick: an airport by its ident, a map point by "lat lon" (core.lua parseLatLon)
function pickCode(p) { return p.kind === "user" ? p.lat.toFixed(5) + " " + p.lon.toFixed(5) : p.ident }

// what can't be undone (CLR, LOAD over a plan, SAVE over a saved one, DEL a saved one) asks for a second press of the
// same key within a few seconds, as real units confirm it; the key shows SURE? meanwhile
const armed = ref(null)
let armTimer = null
function confirmed(key, fn) {
  return () => {
    if (armed.value !== key) { armed.value = key; clearTimeout(armTimer); armTimer = setTimeout(() => { armed.value = null }, 3000); return }
    armed.value = null
    fn()
  }
}
watch(page, () => { armed.value = null })

// the catalog of saved plans (PLANS page): asked when the page opens, sent again after every change
const catalog = shallowRef(null)
const plans = computed(() => arr(catalog.value && catalog.value.plans))
events.on("BeamNGFlightPlans", c => { catalog.value = c || null })
const planCur = ref(0)
watch(plans, l => { if (planCur.value >= l.length) planCur.value = Math.max(0, l.length - 1) })
watch(page, p => { if (p === "PLANS") fpl("catalog") }, { immediate: true })
const plansPage = ref(null)
const defaultName = computed(() => {
  const w = arr(plan.value && plan.value.waypoints)
  return w.length ? w[0].ident + (w.length > 1 ? "-" + w[w.length - 1].ident : "") : ""
})
function saveName() { return (plansPage.value && plansPage.value.name()) || defaultName.value }
function doSave() {
  fpl("save", saveName())
  if (plansPage.value) plansPage.value.clear()
}
// Enter in the name box: SAVE (a second Enter / SAVE when it would overwrite)
const saveKey = confirmed("save", doSave)
function savePlan() {
  if (!planLen.value) return
  const n = saveName().toLowerCase()
  if (plans.value.some(p => p.name.toLowerCase() === n)) saveKey()
  else doSave()
}

// SYS: which view (SETUP, STATUS, DEBUG) and the cursor on its settings; the versions are asked again on opening
// (BeamNG.Earth's app may have connected since, the vehicle changed)
const sysView = ref("SETUP")
const sysCur = ref(0)
const sysPage = ref(null)
watch(sysView, () => { sysCur.value = 0 })
watch([page, sysView], ([p]) => { if (p === "SYS") setting("get") })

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
  if (folded.value) fold(false)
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
  const p = pick.value
  if (page.value === "MAP" && p && p.kind === "plan") {
    const i = planIndex(p)
    keys = [
      { label: "DTO", title: "direct to " + p.ident + " (the plan carries on after it)", act: picked(() => fpl("dto", i)) },
      { label: "ACT LEG", title: "make the leg to " + p.ident + " the active one", act: i > 1 && picked(() => fpl("activate", i)) },
      { label: "DEL", title: "remove " + p.ident + " from the plan", act: picked(() => del(i)) },
      { label: "INFO", title: p.ident + "'s details", act: p.airport && picked(() => showInfo(p.ident)) },
      { label: "CLR", title: "drop the pick (or right click the map)", act: () => { pick.value = null } },
    ]
  } else if (page.value === "MAP" && p) {
    const ins = p.kind === "plan" ? null : insertAt(p)
    const name = p.kind === "user" ? "this point" : p.ident
    keys = [
      { label: "DTO", title: "direct to " + name, act: picked(() => directTo(pickCode(p))) },
      { label: "+FPL", title: "add " + name + " to the end of the flight plan", act: picked(() => fpl("add", pickCode(p))) },
      { label: "INS", title: ins ? "insert " + name + " between " + ins.after + " and " + ins.before + " (where it adds the least distance)" : "insert into the route (needs two waypoints)",
        act: ins && picked(() => fpl("add", pickCode(p), ins.at)) },
      { label: "INFO", title: name + "'s details", act: p.kind === "airport" && picked(() => showInfo(p.ident)) },
      { label: "CLR", title: "drop the pick (or right click the map)", act: () => { pick.value = null } },
    ]
  } else if (page.value === "MAP" && mapMenu.value) {
    const base = b => () => { layers.base = layers.base === b ? "off" : b }
    keys = [
      { label: "TOPO", title: "topographic base map (hillshade, water, roads) from BeamNG.Earth", on: layers.base === "map", act: base("map") },
      { label: "SAT", title: "satellite base map from BeamNG.Earth", on: layers.base === "sat", act: base("sat") },
      { label: "TERRAIN", title: "terrain shading: red above you or less than 100 ft below, yellow 100 to 1000 ft below", on: layers.terrain,
        act: () => { layers.terrain = !layers.terrain } },
      { label: "TRK " + trackText(layers.trackS), title: "track vector: where you'll be in this long at this track and ground speed (press for the next)",
        on: layers.trackS > 0, act: nextTrack },
      { label: "BACK", title: "back to the map keys", act: () => { mapMenu.value = false } },
    ]
  } else if (page.value === "MAP") {
    keys = [
      { label: "RNG −", title: "range in (wheel up over the map)", act: rangeAt.value > 0 && (() => zoom(-1)) },
      { label: "RNG +", title: "range out (wheel down over the map)", act: rangeAt.value < SETTINGS.mapRangesNm.length - 1 && (() => zoom(1)) },
      { label: trackUp.value ? "TRK UP" : "NORTH UP", title: "map orientation: track up / north up", act: () => { trackUp.value = !trackUp.value } },
      { label: "HELI", title: "show heliports too", on: !!props.apt.showAll, act: () => airport("showAll", !props.apt.showAll) },
      { label: "MAP", title: "map layers: base map, terrain, track vector", act: () => { mapMenu.value = true } },
    ]
  } else if (page.value === "FPL") {
    const c = cursor.value, n = planLen.value, onWp = c < n, lua = c + 1   // (Lua: 1-based)
    keys = [
      { label: "ACT LEG", title: "make the leg to the cursor's waypoint the active one", act: onWp && c > 0 && (() => fpl("activate", lua)) },
      { label: "DTO", title: "direct to the cursor's waypoint (the plan carries on after it)", act: onWp && (() => fpl("dto", lua)) },
      { label: "DEL", title: "remove the cursor's waypoint", act: onWp && (() => del(lua)) },
      { label: "▲", title: "move the cursor's waypoint up", act: onWp && c > 0 && (() => { fpl("up", lua); cursor.value = c - 1 }) },
      { label: "▼", title: "move the cursor's waypoint down", act: onWp && c < n - 1 && (() => { fpl("down", lua); cursor.value = c + 1 }) },
      { label: "INV", title: "invert the plan", act: n > 1 && (() => fpl("invert")) },
      { label: armed.value === "clr" ? "SURE?" : "CLR", title: "clear the plan (press twice)", on: armed.value === "clr", act: n > 0 && confirmed("clr", () => fpl("clear")) },
    ]
  } else if (page.value === "PLANS") {
    const sp = plans.value[planCur.value], n = planLen.value
    const ok = sp && !sp.error   // (a file we couldn't read is listed, with why, but won't load)
    const load = (cmd, key) => n > 0 ? confirmed(key, () => fpl(cmd, sp.file)) : () => fpl(cmd, sp.file)
    keys = [
      { label: armed.value === "load" ? "SURE?" : "LOAD", title: "make it the active plan" + (n ? " (replaces the one you have: press twice)" : ""),
        on: armed.value === "load", act: ok && load("load", "load") },
      { label: armed.value === "inv" ? "SURE?" : "INV", title: "make it the active plan, reversed (the way back)" + (n ? ": press twice" : ""),
        on: armed.value === "inv", act: ok && load("loadInverted", "inv") },
      { label: armed.value === "save" ? "SURE?" : "SAVE", title: "save the active plan under the name in the box (or " + (defaultName.value || "its first and last idents") + ")",
        on: armed.value === "save", act: n > 0 && savePlan },
      { label: armed.value === "del" ? "SURE?" : "DEL", title: "delete the saved plan (press twice)", on: armed.value === "del",
        act: sp && confirmed("del", () => fpl("deletePlan", sp.file)) },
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
  } else if (page.value === "SYS") {
    const v = sysView.value
    const cur = (USER_SETTINGS[v] || [])[sysCur.value]
    keys = [
      { label: "SETUP", title: "settings", on: v === "SETUP", act: () => { sysView.value = "SETUP" } },
      { label: "NETWORK", title: "fly with others: join a Flight server", on: v === "NETWORK", act: () => { sysView.value = "NETWORK" } },
      { label: "STATUS", title: "versions", on: v === "STATUS", act: () => { sysView.value = "STATUS" } },
      { label: "DEBUG", title: "switches for testing (not on real units)", on: v === "DEBUG", act: () => { sysView.value = "DEBUG" } },
      { label: "◀", title: "previous value", act: cur && (() => sysPage.value && sysPage.value.step(-1)) },
      { label: "▶", title: "next value", act: cur && (() => sysPage.value && sysPage.value.step(1)) },
      { label: "DEFAULT", title: "put this setting back to its default", act: cur && (() => setting("set", cur.key, null)) },
    ]
  } else if (page.value === "UTIL") {
    const t = (props.state && props.state.clock && props.state.clock.timer) || {}
    keys = [
      { label: t.running ? "STOP" : "START", title: "start / stop the generic timer", on: !!t.running, act: () => timer("startStop") },
      { label: "RESET", title: "stop the timer, back to zero (counting down: to its set time; press again to clear that to 0)", act: () => timer("reset") },
      { label: t.mode === "down" ? "DOWN" : "UP", title: "count up, or down from a set time (wheel); while stopped",
        on: t.mode === "down", act: !t.running && (() => timer("mode")) },
      { label: "RST FLT", title: "reset the flight timer to zero", act: () => timer("resetFlight") },
      { label: "RST DEP", title: "reset the departure time (now when airborne, else the next lift-off)", act: () => timer("resetDep") },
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
  if (!onBar && page.value === "PLANS") {
    const n = notches(e)
    if (n) planCur.value = Math.max(0, Math.min(plans.value.length - 1, planCur.value + n))
    return
  }
  if (!onBar && page.value === "SYS") {
    const n = notches(e), l = (USER_SETTINGS[sysView.value] || []).length
    if (n && l) sysCur.value = Math.max(0, Math.min(l - 1, sysCur.value + n))
    return
  }
  if (!onBar && page.value === "UTIL") {   // the countdown's set time: the hours, minutes or seconds under the
    // pointer (util.vue's data-unit), while stopped (Lua refuses it running); wheel up: more
    const n = notches(e), t = props.state && props.state.clock && props.state.clock.timer
    const unit = e.target && e.target.closest && e.target.closest("[data-unit]")
    if (n && unit && t && !t.running) timer("set", Math.max(0, (t.set || 0) - n * Number(unit.dataset.unit)))
    return
  }
  if (!onBar && page.value === "FPL") {   // move the cursor (the last row is the empty "end of plan" one)
    const n = notches(e)
    if (n) cursor.value = Math.max(0, Math.min(planLen.value, cursor.value + n))
    return
  }
  if (!onBar && page.value !== "NRST") {   // scroll the page, or the part of it under the pointer that scrolls on
    // its own (data-scroll: HELP's text and menu)
    const own = e.target && e.target.closest && e.target.closest("[data-scroll]")
    const el = own || body.value
    if (el) el.scrollTop += e.deltaMode === 1 ? e.deltaY * 40 : e.deltaY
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
.status { padding: 2px 8px; font-size: 12px; color: var(--bnf-dim); border-top: 1px solid var(--bnf-line); }
.status.warn { color: var(--bnf-warn); }
.minimize {
  cursor: pointer; user-select: none; margin-left: auto; padding: 0 7px; border-radius: 3px; font-weight: bold;
  color: var(--bnf-dim); line-height: 1.3;
}
.minimize:hover { color: var(--bnf-text); background: var(--bnf-sel); }
.data { display: flex; align-items: baseline; gap: 10px; padding: 2px 8px; border-bottom: 1px solid var(--bnf-line); font-size: 12px; white-space: nowrap; overflow: hidden; }
.field { flex: 1; min-width: 0; overflow: hidden; }
.field b, .clock b { font-variant-numeric: tabular-nums; }
.dl { color: var(--bnf-dim); font-size: 10px; margin-right: 4px; }
.clock { margin-left: auto; }
.clock .dl { margin: 0 0 0 4px; }
.body { flex: 1; min-height: 0; overflow: hidden; padding: 6px 8px; }
.body.full { padding: 0; }
.empty { height: 100%; display: flex; align-items: center; justify-content: center; color: var(--bnf-dim); }
.softkeys { display: flex; gap: 4px; padding: 4px 6px; border-top: 1px solid var(--bnf-line); }
.softkey { flex: 1; font-weight: bold; min-height: 1.3em; }
.softkey.off { cursor: default; opacity: .35; }
.softkey.on { background: var(--bnf-on); border-color: var(--bnf-on-line); color: var(--bnf-on-text); }
</style>
