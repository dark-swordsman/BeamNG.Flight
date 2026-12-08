<!-- The Getting Started panel (#84): a welcome in the middle of the screen, as an OS's welcome app. It opens by itself
     at each start (each UI load) until "Don't show this again" is ticked (WELCOME in common.js, kept in settings.json);
     SYS SETUP and HELP's quick reference open it again. It says where the instruments are and what to do first, and
     handles the UI layouts for flying on BeamNG.Earth (Lua: beamngFlight/layout.lua, through core.lua M.layout):
       - which layout BeamNG.Earth uses: every layout with our app, USE switches to it (at once when on BeamNG.Earth);
       - NEW FRESH LAYOUT: only our app and the game's messages and input hints, plus the ticked suggestions
         (BeamNG.Earth's credits, connection, status bar, altitude);
       - COPY: any layout the player has (BeamNG.Earth's first) plus our app; they remove its car apps in UI Apps.
     Each makes a new layout ("BeamNG.Flight", "BeamNG.Flight 2", ...): nothing the player has is overwritten.
     The first start already made one fresh layout and switched to it (layout.lua). -->
<template>
  <div ref="box" class="bnf-box welcome" @wheel.prevent.stop="wheel">
    <div class="head">
      <b>GETTING STARTED</b>
      <span class="bnf-btn close" title="close (SYS or HELP open it again)" @click="WELCOME.open = false">✕</span>
    </div>

    <p>BeamNG.Flight adds flight instruments to plane mods: the <b>PFD</b> (bottom middle), the <b>autopilot panel</b>
      (left of it) and the <b>MFD</b> (top right). The small plane icon left of the autopilot opens a bar to minimize
      them or <b>EDIT LAYOUT</b> (move and resize). <b>Alt+0</b> hides them all.</p>
    <p><b>First flight:</b> spawn a plane on a runway, then on the MFD's SYS page press <b>ZERO RA</b> (once per plane
      model). The MFD's <b>HELP</b> page has the keys and the whole guide.</p>

    <h4>SCREEN LAYOUT ON BEAMNG.EARTH</h4>
    <p v-if="!data" class="dim">Asking the game for its layouts…</p>
    <p v-else-if="data.inactive" class="dim">{{ data.inactive }}.</p>
    <template v-else>
      <p class="dim">A layout is the set of UI apps on screen. BeamNG.Flight's are made for flying: none of the car
        apps. Switch any time in the game's UI Apps menu.</p>
      <div v-for="l in flightLayouts" :key="l.file" class="row" :class="{ cur: l.file === data.used }">
        <span class="name">{{ l.title }}</span>
        <span v-if="l.file === data.used" class="tag">IN USE</span>
        <span v-else class="bnf-btn" title="BeamNG.Earth uses this layout" @click="act('use', l.file)">USE</span>
      </div>

      <h5>NEW FRESH LAYOUT</h5>
      <p class="dim">Only BeamNG.Flight, the game's messages and input hints, and these:</p>
      <label v-for="s in data.suggestions" :key="s.app" class="tick">
        <input type="checkbox" v-model="picks[s.app]" /> <b>{{ s.name }}</b> <span class="dim">· {{ s.why }}</span>
      </label>
      <div class="row"><span class="bnf-btn go" @click="act('fresh', Object.keys(picks).filter(k => picks[k]).join(','))">MAKE FRESH LAYOUT</span></div>

      <h5>COPY A LAYOUT</h5>
      <p class="dim">One of yours with BeamNG.Flight added. Its car apps come along: remove them in UI Apps → Edit apps.</p>
      <!-- (a list, not a <select>: the game's UI doesn't open a select's popup) -->
      <div class="copylist">
        <div v-for="l in data.layouts" :key="l.file" class="row">
          <span class="name">{{ l.title }}<span v-if="!l.earth" class="dim">  ({{ l.type }})</span></span>
          <span class="bnf-btn" title="a new layout: this one plus BeamNG.Flight" @click="act('copy', l.file)">COPY</span>
        </div>
      </div>
    </template>
    <p v-if="data && (data.msg || data.error)" class="msg" :class="{ err: data.error }">{{ data.error || data.msg }}</p>

    <div class="foot">
      <label class="tick"><input type="checkbox" :checked="WELCOME.off" @change="setOff($event.target.checked)" /> Don't show this again</label>
      <span class="bnf-btn" @click="WELCOME.open = false">CLOSE</span>
    </div>
  </div>
</template>

<script setup>
import { ref, reactive, computed, onMounted } from "vue"
import { useEvents } from "@/services/events"
import { WELCOME, WELCOME_OFF, layout, storeSetting } from "./common.js"

// the wheel scrolls the copy list under the pointer, else the panel; swallowed so the game's camera doesn't zoom (as
// the MFD's)
const box = ref(null)
function wheel(e) {
  const el = (e.target && e.target.closest && e.target.closest(".copylist")) || box.value
  if (el) el.scrollTop += e.deltaY
}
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

function act(cmd, arg) { layout(cmd, arg) }
function setOff(on) { WELCOME.off = on; storeSetting(WELCOME_OFF, on ? true : null) }

onMounted(() => layout("list"))
</script>

<style scoped>
.welcome {
  position: absolute; left: 50%; top: 50%; transform: translate(-50%, -50%); z-index: 40;
  width: min(40em, 90vw); max-height: 80vh; overflow-y: auto; padding: 10px 14px; border: 1px solid var(--bnf-bug-line);
}
.head { display: flex; align-items: center; margin-bottom: 6px; letter-spacing: .06em; }
.head b { flex: 1; font-size: 14px; }
p { margin: 4px 0; line-height: 1.4; }
h4 { margin: 12px 0 4px; font-size: 13px; letter-spacing: .06em; }
h5 { margin: 10px 0 2px; font-size: 12px; letter-spacing: .06em; }
.dim { color: var(--bnf-dim); }
.row { display: flex; align-items: center; gap: 8px; padding: 2px 4px; border-radius: 3px; }
.row.cur { background: var(--bnf-bug-bg); box-shadow: inset 3px 0 0 var(--bnf-bug); }
.row .name { flex: 1; }
.tag { font-weight: bold; color: var(--bnf-bug); font-size: 12px; }
.tick { display: block; padding: 2px 4px; cursor: pointer; }
.tick input { vertical-align: middle; margin: 0 4px 0 0; }
.bnf-btn { font-weight: bold; padding: 2px 10px; }
.bnf-btn.go { margin-top: 4px; }
.bnf-btn.off { opacity: .35; cursor: default; }
.copylist { max-height: 12em; overflow-y: auto; border: 1px solid var(--bnf-line); border-radius: 3px; padding: 2px; }
.copylist .row:hover { background: var(--bnf-sel); }
.msg { color: var(--bnf-bug); margin-top: 8px; }
.msg.err { color: var(--bnf-warn); }
.foot { display: flex; align-items: center; justify-content: space-between; margin-top: 12px; padding-top: 8px; border-top: 1px solid var(--bnf-line); }
</style>
