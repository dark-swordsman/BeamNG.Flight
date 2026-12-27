<!-- The Getting Started panel (#84): a welcome in the middle of the screen, as an OS's welcome app. It opens by itself
     at each start (each UI load) until "Don't show this again" is ticked (WELCOME in common.js, kept in settings.json);
     the settings panel's GENERAL tab and HELP's quick reference open it again. It says where the instruments are and
     what to do first, lists the planes to start with (each opens its page in the game's mod repository, #89; Lua:
     core.lua planes / showMod), and leads to the settings panel's UI LAYOUTS tab (layouts.vue) to pick the screen layout. The
     first start already made a fresh layout for flying and switched to it (Lua: beamngFlight/layout.lua).
     SWITCH BACK returns BeamNG.Earth to the layout it used before ours (layout.lua 'back'). That takes our app off
     the screen, this panel with it, so it asks first and says how to come back (the game's HUD Layouts). -->
<template>
  <div class="bnf-box bnf-window" @wheel.prevent.stop="scrollWheel">
    <div class="head">
      <b>GETTING STARTED</b>
      <span class="bnf-btn" title="close (SETTINGS or HELP open it again)" @click="WELCOME.open = false">✕</span>
    </div>
    <div class="body" data-scroll>
      <p>BeamNG.Flight adds flight instruments to plane mods: the <b>PFD</b> (bottom middle), the <b>autopilot panel</b>
        (left of it) and the <b>MFD</b> (top right). <b>Alt+0</b> hides them all.</p>
      <p>The small plane icon left of the autopilot is BeamNG.Flight's own: its bar minimizes the instruments, moves
        them (<b>EDIT LAYOUT</b>) and opens the <b>SETTINGS</b>.</p>
      <p><b>First flight:</b> spawn a plane on a runway, then on the MFD's SYS page press <b>ZERO RA</b> (once per plane
        model). The MFD's <b>HELP</b> page has the keys and the whole guide.</p>

      <h5>PLANES</h5>
      <p>The instruments and the map work in any plane. The autopilot needs to know a plane's
        controls, and it knows these well. <b>MOD PAGE</b> opens the plane in the game's
        mod repository, where you can subscribe to it.</p>
      <div v-for="p in planeList" :key="p.model" class="plane">
        <span class="name">{{ p.name }}</span>
        <span v-if="p.installed" class="have">INSTALLED</span>
        <span class="bnf-btn" @click="showMod(p.id)">MOD PAGE</span>
      </div>
      <p v-if="planeData && planeData.error" class="err">{{ planeData.error }}</p>

      <h5>SCREEN LAYOUT</h5>
      <p>On BeamNG.Earth you're on a UI layout made for flying: the instruments and BeamNG.Earth's credits, connection
        and status bar, none of the car apps. Make or pick another, or switch back to the one you had:</p>
      <div v-if="!confirm" class="row">
        <span class="bnf-btn" @click="layouts">CHOOSE A LAYOUT…</span>
        <span v-if="back" class="bnf-btn danger" :title="'BeamNG.Earth goes back to ' + back.title" @click="confirm = true">SWITCH BACK</span>
      </div>
      <div v-else class="confirm">
        <p>Back to <b>{{ back.title }}</b>: the instruments leave the screen. To come back to them, open the game's
          menu → <b>UI Apps</b>, and under <b>HUD Layouts</b> press <b>Use</b> on <b>{{ usedTitle }}</b>.</p>
        <div class="row">
          <span class="bnf-btn danger" @click="layout('back'); confirm = false">SWITCH BACK</span>
          <span class="bnf-btn" @click="confirm = false">CANCEL</span>
        </div>
      </div>
      <p v-if="data && data.error" class="err">{{ data.error }}</p>
    </div>
    <div class="foot">
      <label class="tick"><input type="checkbox" :checked="WELCOME.off" @change="setWelcomeOff($event.target.checked)" /> Don't show this again</label>
      <span class="bnf-btn" @click="WELCOME.open = false">CLOSE</span>
    </div>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from "vue"
import { useEvents } from "@/services/events"
import { WELCOME, PANEL, setWelcomeOff, scrollWheel, layout, planes, showMod } from "./common.js"

// the layouts (Lua's layout.list()): the one to go back to, while BeamNG.Earth uses another
const data = ref(null)
const confirm = ref(false)
useEvents().on("BeamNGFlightLayouts", d => { data.value = d || {} })
const back = computed(() => { const d = data.value; return d && d.before && d.before.file !== d.used ? d.before : null })
const usedTitle = computed(() => {
  const d = data.value, l = d && Array.isArray(d.layouts) && d.layouts.find(x => x.file === d.used)
  return l ? l.title : "BeamNG.Flight"
})
// the planes to start with (Lua's planes(): profiles with mod.suggest), each with whether it's installed
const planeData = ref(null)
useEvents().on("BeamNGFlightPlanes", d => { planeData.value = d || {} })
const planeList = computed(() => (planeData.value && Array.isArray(planeData.value.planes)) ? planeData.value.planes : [])
onMounted(() => { layout("list"); planes() })

function layouts() { WELCOME.open = false; PANEL.tab = "layouts"; PANEL.open = true }
</script>

<style scoped>
.danger { background: #b71c1c; border-color: #e57373; color: #fff; }
.confirm { margin-top: 4px; padding: 4px 8px; border-left: 3px solid #e57373; background: rgba(183, 28, 28, 0.12); }
.err { color: var(--bnf-warn); }
.plane { display: flex; align-items: center; gap: 8px; padding: 2px 0; }
.plane .name { flex: 1; }
.plane .have { font-size: .85em; opacity: .7; letter-spacing: .04em; }
</style>
