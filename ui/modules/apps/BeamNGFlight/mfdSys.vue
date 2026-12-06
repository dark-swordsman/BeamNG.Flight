<!-- MFD page SYS, as a real unit's system pages: SETUP (the user's settings), STATUS (each part's version), and DEBUG
     (ours only: switches for testing that real units don't have). `view` picks one (the softkeys, mfd.vue). On SETUP
     and DEBUG a cursor (click a row, or the wheel) picks a setting and the ◀ ▶ softkeys or a click on its value change
     it, as a real setup page's cursor and knob. Settings are stored by Lua (settings.lua) and kept across restarts. -->
<template>
  <div class="sys">
    <h3>{{ view === "STATUS" ? "SYSTEM STATUS" : view === "DEBUG" ? "DEBUG" : "SYSTEM SETUP" }}</h3>
    <template v-if="view === 'STATUS'">
      <div v-for="r in status" :key="r[0]" class="row stat"><span class="label">{{ r[0] }}</span><span class="value">{{ r[1] }}</span></div>
    </template>
    <template v-else>
      <div v-for="(s, i) in rows" :key="s.key" class="row" :class="{ cur: cursor === i }" @click="emit('cursor', i)">
        <span class="label">{{ s.label }}</span>
        <span class="value" :class="{ changed: !isDefault(s.key) }" title="click: next value" @click="step(s, 1)">{{ s.text(SETTINGS[s.key]) }}</span>
      </div>
      <p v-if="rows[cursor] && rows[cursor].note" class="note">{{ rows[cursor].note }}</p>
      <p class="note">{{ view === "DEBUG" ? "For testing; not on real units." : "Changed values (in cyan) are kept across restarts; DEFAULT puts one back." }}</p>
    </template>
  </div>
</template>

<script setup>
import { computed } from "vue"
import { SETTINGS, USER_SETTINGS, SYS, BUILD, isDefault, setting } from "./common.js"

const props = defineProps({
  view: { type: String, default: "SETUP" },
  cursor: { type: Number, default: 0 },
})
const emit = defineEmits(["cursor"])

const rows = computed(() => USER_SETTINGS[props.view] || [])

// the setting's next (by = 1) or previous (-1) value, wrapping (as a knob on a list)
function step(s, by) {
  const i = s.values.indexOf(SETTINGS[s.key])
  setting("set", s.key, s.values[((i < 0 ? 0 : i + by) + s.values.length) % s.values.length])
}
defineExpose({ step: by => { const s = rows.value[props.cursor]; if (s) step(s, by) } })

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
.note { color: var(--bnf-dim); margin: 8px 4px 0; line-height: 1.4; }
</style>
