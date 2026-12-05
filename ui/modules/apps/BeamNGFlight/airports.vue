<!-- The airports panel: the nearest airports and direct-to, through beamngFlight_core.airport(cmd, arg)
     (lua/ge/extensions/beamngFlight/direct.lua). `apt` is the last 'BeamNGFlightAirports' message (about once a
     second), `dto` the direct-to from the flight state. -->
<template>
  <div class="bnf-box bnf-apt">
    <div class="head">
      <b class="title">AIRPORTS</b>
      <span class="reason">{{ apt.reason || "" }}</span>
      <span class="bnf-btn" :class="{ on: apt.showAll }" title="show heliports too" @click="airport('showAll', !apt.showAll)">+HELI</span>
    </div>
    <div v-if="dto" class="dto">
      <span class="what" :title="dto.name">DTO {{ dto.ident }} · {{ brgText(dto.brg) }} · {{ nm(dto.dist) }} nm · {{ eta(dto.eta) }}</span>
      <span class="bnf-btn" title="set the heading bug to the bearing" @click="airport('hdg')">HDG</span>
      <span class="bnf-btn" title="clear direct-to" @click="airport('clear')">✕</span>
    </div>
    <div class="code">
      <!-- v-bng-text-input: setCEFTyping on focus / blur, or the game keeps the keystrokes -->
      <input v-model="code" v-bng-text-input type="text" placeholder="ident, ICAO or IATA" spellcheck="false" @keydown.enter="go">
      <span class="bnf-btn" @click="go">DTO</span>
    </div>
    <div v-if="msg" class="msg">{{ msg }}</div>
    <div v-for="a in arr(apt.airports)" :key="a.ident" class="airport" :class="{ active: dto && dto.ident === a.ident }"
      :title="a.name + (a.city ? ' (' + a.city + ')' : '') + ': direct to'" @click="airport('dto', a.ident)">
      <b class="ident">{{ a.ident }}</b>
      <span class="name">{{ a.name }}</span>
      <span class="dist">{{ nm(a.dist) }} nm</span>
      <span class="brg">{{ brgText(a.brg) }}</span>
      <span class="rwy">{{ a.rwyFt ? a.rwyFt + "'" : (a.kind === "heliport" ? "H" : "") }}</span>
    </div>
  </div>
</template>

<script setup>
import { ref, watch } from "vue"
import { vBngTextInput } from "@/common/directives"
import { SETTINGS, arr, nm, eta, brgText, airport } from "./common.js"

const props = defineProps({
  apt: { type: Object, default: () => ({}) },
  dto: { type: Object, default: null },
})

const code = ref("")
function go() {
  const c = code.value.trim()
  if (c) airport("dto", c)
}

// a message (e.g. "no airport XYZ") comes with one list update; keep it up a few seconds
const msg = ref("")
let msgTimer = null
watch(() => props.apt, a => {
  if (!a || !a.msg) return
  msg.value = a.msg
  clearTimeout(msgTimer)
  msgTimer = setTimeout(() => { msg.value = "" }, SETTINGS.messageMs)
})
</script>

<style scoped>
.head { display: flex; align-items: center; gap: 6px; }
.title { letter-spacing: .05em; }
.reason { flex: 1; opacity: .7; font-size: 11px; }
.bnf-btn.on { background: #2e7d32; }
.dto { display: flex; align-items: center; gap: 6px; margin-top: 5px; color: #e040fb; font-weight: bold; }
.dto .what { flex: 1; }
.dto .bnf-btn { color: #eef1f4; font-weight: normal; }
.code { display: flex; gap: 4px; margin-top: 5px; }
.code input {
  flex: 1; min-width: 0; background: rgba(255, 255, 255, 0.08); color: #eef1f4; border: 1px solid rgba(255, 255, 255, 0.2);
  border-radius: 3px; padding: 2px 6px; font-size: 12px; text-transform: uppercase;
}
.msg { margin-top: 4px; font-size: 11px; color: #ffb300; }
.airport { display: flex; gap: 6px; margin-top: 3px; cursor: pointer; font-size: 12px; }
.airport.active { color: #e040fb; }
.ident { width: 58px; overflow: hidden; }
.name { flex: 1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; opacity: .85; }
.dist { width: 44px; text-align: right; }
.brg { width: 34px; text-align: right; }
.rwy { width: 46px; text-align: right; opacity: .7; }
</style>
