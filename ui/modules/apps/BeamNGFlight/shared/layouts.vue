<!-- The game's UI layouts for flying on BeamNG.Earth (#84), the settings panel's UI LAYOUTS tab (settingsPanel.vue).
     A UI layout is the set of the game's UI apps on screen; ours are made for flying (none of the car apps). Lua:
     beamngFlight/layout.lua, through core.lua M.layout, answered with 'BeamNGFlightLayouts'.
       - which layout BeamNG.Earth uses: every layout with our app, USE switches to it (at once when on BeamNG.Earth);
       - MAKE FRESH LAYOUT: only our app and the game's messages and input hints, plus the ticked suggestions
         (BeamNG.Earth's credits, connection, status bar, altitude);
       - COPY: any layout the player has (BeamNG.Earth's first) plus our app; they remove its car apps in UI Apps.
     Each makes a new layout ("BeamNG.Flight 2", "BeamNG.Flight (.Earth)", ...): nothing the player has is overwritten.
     The first start already made one fresh layout and switched to it (layout.lua). -->
<template>
  <div class="layouts">
    <p v-if="!data" class="dim">Asking the game for its layouts…</p>
    <p v-else-if="data.inactive" class="dim">{{ data.inactive }}.</p>
    <template v-else>
      <p class="dim">A UI layout is the set of the game's UI apps on screen; BeamNG.Flight's are made for flying, with
        none of the car apps.</p>
      <h5>FLIGHT LAYOUTS</h5>
      <p class="dim">Layouts with the BeamNG.Flight instruments. BeamNG.Earth shows the one IN USE (or pick one in the
        game's UI Apps → HUD Layouts).</p>
      <div class="list" data-scroll>
        <div v-for="l in flightLayouts" :key="l.file" class="row" :class="{ cur: l.file === data.used }">
          <span class="name">{{ l.title }}</span>
          <span v-if="l.file === data.used" class="tag">IN USE</span>
          <span v-else class="bnf-btn" title="BeamNG.Earth uses this layout" @click="layout('use', l.file)">USE</span>
        </div>
      </div>

      <h5>NEW FRESH LAYOUT</h5>
      <p class="dim">Only BeamNG.Flight, the game's messages and input hints, and these:</p>
      <label v-for="s in data.suggestions" :key="s.app" class="tick">
        <input type="checkbox" v-model="picks[s.app]" /> <b>{{ s.name }}</b> <span class="dim">· {{ s.why }}</span>
      </label>
      <div class="row"><span class="bnf-btn go" @click="layout('fresh', Object.keys(picks).filter(k => picks[k]).join(','))">MAKE FRESH LAYOUT</span></div>

      <h5>COPY A LAYOUT</h5>
      <p class="dim">One of yours with BeamNG.Flight added. Its car apps come along: remove them in UI Apps → Edit apps.</p>
      <!-- (a list, not a <select>: the game's UI doesn't open a select's popup) -->
      <div class="list" data-scroll>
        <div v-for="l in data.layouts" :key="l.file" class="row">
          <span class="name">{{ l.title }}<span v-if="!l.earth" class="dim">  ({{ l.type }})</span></span>
          <span class="bnf-btn" title="a new layout: this one plus BeamNG.Flight" @click="layout('copy', l.file)">COPY</span>
        </div>
      </div>
    </template>
    <p v-if="data && (data.msg || data.error)" class="msg" :class="{ err: data.error }">{{ data.error || data.msg }}</p>
  </div>
</template>

<script setup>
import { ref, reactive, computed, onMounted } from "vue"
import { useEvents } from "@/services/events"
import { layout } from "./common.js"

const data = ref(null)
const picks = reactive({})
const flightLayouts = computed(() => ((data.value && data.value.layouts) || []).filter(l => l.flight))

const events = useEvents()
events.on("BeamNGFlightLayouts", d => {
  d = d || {}
  // (Lua sends lists as arrays, or objects when empty)
  d.layouts = Array.isArray(d.layouts) ? d.layouts : []
  d.suggestions = Array.isArray(d.suggestions) ? d.suggestions : []
  if (!data.value) for (const s of d.suggestions) picks[s.app] = !!s.on   // (the ticks only at first)
  data.value = d
})

onMounted(() => layout("list"))
</script>

<style scoped>
/* the two lists (flight layouts, layouts to copy): bordered, their rows half again as tall as a plain row, text and
   buttons scaled with them */
.list { max-height: 15em; overflow-y: auto; border: 1px solid var(--bnf-line); border-radius: 3px; padding: 2px; }
.list .row { font-size: 16px; padding: 5px 6px; }
.list .row:hover { background: var(--bnf-sel); }
.list .bnf-btn { font-size: 14px; padding: 4px 12px; }
.row.cur, .row.cur:hover { background: var(--bnf-bug-bg); box-shadow: inset 3px 0 0 var(--bnf-bug); }
.tag { font-weight: bold; color: var(--bnf-bug); font-size: 14px; padding: 0 12px; }
.msg { color: var(--bnf-bug); margin-top: 8px; }
.msg.err { color: var(--bnf-warn); }
</style>
