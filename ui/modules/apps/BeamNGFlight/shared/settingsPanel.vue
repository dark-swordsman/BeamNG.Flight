<!-- The settings panel (#84): BeamNG.Flight's own settings that aren't the avionics' (those stay on the MFD's SYS
     page, as a real unit's setup pages). Opened from the dock icon's SETTINGS (dock.vue), and from the Getting Started
     panel; a window in the middle of the screen with tabs (PANEL in common.js: open, tab):
       GENERAL      the Getting Started panel: open it, show it at each start or not
       INSTRUMENTS  where the instruments are on screen (shared/layout.js): show / minimize each, EDIT LAYOUT (move
                    and resize; closes this panel), RESET (press twice)
       UI LAYOUTS   the game's UI layouts for flying on BeamNG.Earth (layouts.vue) -->
<template>
  <div class="bnf-box bnf-window settings" @wheel.prevent.stop="scrollWheel">
    <div class="head">
      <b>BEAMNG.FLIGHT SETTINGS</b>
      <span class="bnf-btn" title="close" @click="PANEL.open = false">✕</span>
    </div>
    <div class="tabs">
      <span v-for="t in TABS" :key="t.id" class="bnf-btn tab" :class="{ on: PANEL.tab === t.id }" @click="PANEL.tab = t.id">{{ t.label }}</span>
    </div>
    <div class="body" data-scroll>
      <template v-if="PANEL.tab === 'general'">
        <h5>GETTING STARTED</h5>
        <p class="dim">The welcome panel: where the instruments are, the first flight, the screen layout.</p>
        <label class="tick"><input type="checkbox" :checked="!WELCOME.off" @change="setWelcomeOff(!$event.target.checked)" /> Show it at each start</label>
        <div class="row"><span class="bnf-btn" @click="PANEL.open = false; WELCOME.open = true">OPEN GETTING STARTED</span></div>
      </template>

      <template v-else-if="PANEL.tab === 'instruments'">
        <h5>SHOWN</h5>
        <div v-for="p in parts" :key="p.id" class="row">
          <span class="name">{{ p.label }} <span class="dim">· {{ p.name }}</span></span>
          <span class="bnf-btn tog" :class="{ on: !LAYOUT.items[p.id].min }" @click="toggle(p.id)">{{ LAYOUT.items[p.id].min ? "MINIMIZED" : "SHOWN" }}</span>
        </div>
        <h5>PLACE AND SIZE</h5>
        <div class="row">
          <span class="bnf-btn" title="move and resize the instruments (Alt+9)" @click="PANEL.open = false; LAYOUT.editing = true">EDIT LAYOUT</span>
          <span class="bnf-btn" :class="{ sure: resetArmed }" title="every instrument back to its default place and size (press twice)" @click="reset">{{ resetArmed ? "SURE?" : "RESET" }}</span>
        </div>
        <p class="dim">Move and resize the PFD, autopilot panel and MFD, and the BeamNG.Flight icon. Also Alt+9, or the
          icon's bar. Kept across restarts; Alt+0 hides them all.</p>
      </template>

      <Layouts v-else-if="PANEL.tab === 'layouts'" />
    </div>
  </div>
</template>

<script setup>
import { ref, onBeforeUnmount } from "vue"
import { PANEL, WELCOME, setWelcomeOff, scrollWheel } from "./common.js"
import { LAYOUT, saveLayout, resetLayout } from "./layout.js"
import Layouts from "./layouts.vue"

defineProps({ parts: { type: Array, default: () => [] } })   // the instruments, [{ id, label, name }] (app.vue PARTS)

const TABS = [
  { id: "general", label: "GENERAL" },
  { id: "instruments", label: "INSTRUMENTS" },
  { id: "layouts", label: "UI LAYOUTS" },
]

function toggle(id) { LAYOUT.items[id].min = !LAYOUT.items[id].min; saveLayout() }

// RESET asks for a second press within a few seconds (as edit mode's)
const resetArmed = ref(false)
let resetTimer = null
function reset() {
  if (!resetArmed.value) { resetArmed.value = true; resetTimer = setTimeout(() => { resetArmed.value = false }, 3000); return }
  clearTimeout(resetTimer); resetArmed.value = false
  resetLayout()
}
onBeforeUnmount(() => clearTimeout(resetTimer))
</script>

<style scoped>
/* one height for every tab (about what UI LAYOUTS needs), so switching tabs doesn't resize it; more scrolls inside */
.settings { height: min(46em, 80vh); }
.tabs { display: flex; gap: 4px; margin-bottom: 6px; }
.tab { color: var(--bnf-dim); font-size: 15px; padding: 3px 12px; }
.tab.on { color: var(--bnf-text); background: var(--bnf-sel); box-shadow: inset 0 -2px 0 var(--bnf-bug); }
.body { overflow-y: auto; min-height: 0; flex: 1; }
.tog { min-width: 7em; color: var(--bnf-dim); }
.tog.on { color: var(--bnf-text); box-shadow: inset 0 -2px 0 var(--bnf-bug); }
.sure { background: var(--bnf-pending); color: var(--bnf-on-text); }
</style>
