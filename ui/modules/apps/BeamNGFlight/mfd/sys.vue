<!-- MFD page SYS, as a real unit's system pages: SETUP (the user's settings), STATUS (each part's version), and DEBUG
     (ours only: switches for testing that real units don't have, and the plane's position in the game's coordinates). `view` picks one (the softkeys, mfd.vue). On SETUP
     and DEBUG a cursor (click a row, or the wheel) picks a setting and the ◀ ▶ softkeys or a click on its value change
     it, as a real setup page's cursor and knob. Settings are stored by Lua (settings.lua) and kept across restarts.
     The instruments' places and the game's UI layouts are in the settings panel (shared/settingsPanel.vue), not here:
     they're the mod's, not the avionics'. -->
<template>
  <div class="sys">
    <h3>{{ view === "STATUS" ? "SYSTEM STATUS" : view === "DEBUG" ? "DEBUG" : view === "NETWORK" ? "FLYING WITH OTHERS" : "SYSTEM SETUP" }}</h3>
    <template v-if="view === 'STATUS'">
      <div v-for="r in status" :key="r[0]" class="row stat"><span class="label">{{ r[0] }}</span><span class="value">{{ r[1] }}</span></div>
    </template>
    <template v-else-if="view === 'NETWORK'">
      <!-- Joining a Flight server (docs/feature-specs/network.md): JOIN stores the address and name, and Lua connects
           through the companion; LEAVE clears the stored address (it stays in the box, to join again). -->
      <div class="row stat"><span class="label">Your name (what others see)</span>
        <input v-model="name" v-bng-text-input class="net-name" type="text" maxlength="24" placeholder="player" spellcheck="false" @keydown.enter="join"></div>
      <div class="row stat"><span class="label">Flight server (address or address:port)</span>
        <input v-model="server" v-bng-text-input class="net-server" type="text" maxlength="100" placeholder="from whoever runs it" spellcheck="false" @keydown.enter="join"></div>
      <div class="row stat">
        <span class="bnf-btn net-join" :class="{ off: !canJoin }" title="connect to this server with this name" @click="join">{{ NET.server ? "UPDATE" : "JOIN" }}</span>
        <span class="bnf-btn net-leave" :class="{ off: !NET.server }" title="disconnect; no address stored" @click="leave">LEAVE</span>
        <span class="value net-status" :class="{ bad: net.bad, unset: !NET.server }">{{ net.text }}</span>
      </div>
      <p class="note">Others on the server see your name and hear you on the radio. Needs the BeamNG.Flight companion. What is sent: HELP, Data and network.</p>
    </template>
    <template v-else>
      <div v-for="(s, i) in rows" :key="s.key" class="row" :class="{ cur: cursor === i }" @click="emit('cursor', i)">
        <span class="label">{{ s.label }}</span>
        <span class="value" :class="{ changed: !isDefault(s.key) }" title="click: next value" @click="step(s, 1)">{{ s.text(SETTINGS[s.key]) }}</span>
      </div>
      <template v-if="view === 'SETUP'">
        <h3 class="sub">RADAR ALTIMETER{{ state && state.model ? " · " + state.model : "" }}</h3>
        <div class="row stat"><span class="label">Zero (wheels to the plane's position)</span>
          <span class="value" :class="{ unset: !num(zero) }">{{ num(zero) ? zero.toFixed(2) + " m" : "not set" }}</span></div>
        <div class="row stat"><span class="label">Reads now</span>
          <span class="value">{{ num(ra) ? Math.round(ra * FT) + " ft" : "--- (BeamNG.Earth only)" }}</span></div>
        <div class="row stat">
          <span class="bnf-btn" title="parked on the ground: this height becomes 0" @click="raZero('set')">ZERO RA</span>
          <span class="bnf-btn" :class="{ off: !num(zero) }" title="forget this plane's zero" @click="num(zero) && raZero('clear')">CLEAR</span>
        </div>
        <p class="note">Park the plane on level ground, then ZERO RA: the radar altitude reads 0 on the wheels. Kept per plane model.</p>
      </template>
      <template v-if="view === 'DEBUG'">
        <h3 class="sub">WORLD POSITION</h3>
        <div class="row stat"><span class="label">x / y / z (game, m)</span>
          <span class="value">{{ world ? world.x.toFixed(0) + " / " + world.y.toFixed(0) + " / " + world.z.toFixed(0) : "---" }}</span></div>
        <div class="row stat"><span class="label">From the map's origin</span>
          <span class="value">{{ world ? (Math.hypot(world.x, world.y, world.z) / 1000).toFixed(1) + " km" : "---" }}</span></div>
        <p class="note">Far from the origin (about 100 km and more) the physics loses precision and the plane shakes. BeamNG.Earth moves the origin with the plane; a plain map doesn't.</p>
      </template>
      <p v-if="rows[cursor] && rows[cursor].note" class="note">{{ rows[cursor].note }}</p>
      <p class="note">{{ view === "DEBUG" ? "For testing; not on real units." : "Changed values (in cyan) are kept across restarts; DEFAULT puts one back." }}</p>
    </template>
  </div>
</template>

<script setup>
import { ref, computed, watch } from "vue"
import { vBngTextInput } from "@/common/directives"
import { SETTINGS, USER_SETTINGS, SYS, BUILD, FT, num, isDefault, setting, raZero, NET, setNet } from "../shared/common.js"

const props = defineProps({
  state: { type: Object, default: null },
  view: { type: String, default: "SETUP" },
  cursor: { type: Number, default: 0 },
})
const emit = defineEmits(["cursor"])

const zero = computed(() => props.state && props.state.raZero)
const ra = computed(() => props.state && props.state.fields && props.state.fields.ra)
const world = computed(() => props.state && props.state.world && num(props.state.world.x) ? props.state.world : null)

const rows = computed(() => USER_SETTINGS[props.view] || [])

// the setting's next (by = 1) or previous (-1) value, wrapping (as a knob on a list)
function step(s, by) {
  const i = s.values.indexOf(SETTINGS[s.key])
  setting("set", s.key, s.values[((i < 0 ? 0 : i + by) + s.values.length) % s.values.length])
}
defineExpose({ step: by => { const s = rows.value[props.cursor]; if (s) step(s, by) } })

// the two boxes start from what's stored (which can arrive after the page opened)
const server = ref(NET.server), name = ref(NET.name)
watch(() => NET.server, v => { if (v) server.value = v })
watch(() => NET.name, v => { name.value = v })
const canJoin = computed(() => {
  const s = server.value.trim()
  return s !== "" && !/\s/.test(s) && (s !== NET.server || name.value.trim() !== NET.name)
})
function join() { if (canJoin.value) setNet(server.value.trim(), name.value.trim()) }
function leave() { if (NET.server) setNet("", name.value.trim()) }
// how the link is, from Lua (net.lua M.ui): players counts us too
const net = computed(() => {
  const n = props.state && props.state.net
  if (!NET.server) return { text: "not joined" }
  if (!n) return { text: "---" }
  if (n.state === "ok") return { text: "joined · " + (n.players > 1 ? n.players + " players" : "no one else yet") }
  return { text: n.reason || n.state, bad: true }
})

const status = computed(() => {
  const v = SYS.versions || {}
  return [
    ["BeamNG.Flight", v.flight === "dev" ? "development copy" : v.flight || "---"],
    ["  panel", BUILD],
    ["  Lua loaded at", v.luaLoadedAt || "---"],
    ["BeamNG.drive", v.game || "---"],
    ["BeamNG.Earth", v.earth || (v.earthApi ? "app not connected" : "not loaded")],
    ["  modding API", v.earthApi || "---"],
    ["Vehicle", v.vehicle || "none"],
  ]
})
</script>

<style scoped>
.sys { font-size: 12px; }
h3 { margin: 0 0 6px; font-size: 13px; letter-spacing: .06em; }
.row { display: flex; gap: 8px; padding: 2px 4px; border-radius: 3px; cursor: pointer; }
.row.stat { cursor: default; white-space: pre; }
.row:not(.stat):hover { background: var(--bnf-sel); }
.row.cur { background: var(--bnf-bug-bg); box-shadow: inset 0 0 0 1px var(--bnf-bug-line), inset 3px 0 0 var(--bnf-bug); }
.label { flex: 1; }
.value { font-weight: bold; }
.value.changed { color: var(--bnf-bug); }
h3.sub { margin-top: 12px; }
.row.stat .bnf-btn { padding: 1px 8px; font-weight: bold; }
.bnf-btn.off { opacity: .35; cursor: default; }
.value.unset { color: var(--bnf-dim); }
.value.bad { color: var(--bnf-warn); white-space: normal; }
input {
  width: 15em; box-sizing: border-box; font: bold 12px sans-serif; padding: 1px 6px; border-radius: 3px;
  background: var(--bnf-btn); color: var(--bnf-text); border: 1px solid var(--bnf-line); outline: none;
}
input:focus { border-color: var(--bnf-bug-line); }
.note { color: var(--bnf-dim); margin: 8px 4px 0; line-height: 1.4; }
</style>
