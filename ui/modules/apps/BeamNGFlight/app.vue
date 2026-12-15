<!-- BeamNG.Flight: all flight instruments in one app that covers the screen (transparent; only the instruments take
     clicks). Each instrument is its own component:
       PFD        pfd/pfd.vue              the flight state on a canvas
       autopilot  autopilot/autopilot.vue  the AP panel
       MFD        mfd/mfd.vue              pages (mfd/map.vue, fpl.vue, ...: MAP, FPL, PLANS, NRST, DTO, INFO, SYS, HELP)
                                           and softkeys
     radio/: the radio's audio out (radio.js, #97): Web Audio, started here, fed by 'BeamNGFlightRadio'.
     shared/: settings, units, formatting and calls into Lua (common.js), the map's styles (mapStyle.js), the layout.
     Layout (#9): each instrument sits in a Placed box (shared/placed.vue) at the place and size the player gave it
     (shared/layout.js, kept in settings.json). The dock (shared/dock.vue), our small icon, opens a taskbar: a tab per
     instrument to show / minimize it, EDIT LAYOUT and SETTINGS. In edit mode every box gets move and resize handles and the bar
     on top has RESET and DONE.
     The game uses this file instead of app.js because it sits next to app.json (lua/ge/extensions/ui/apps.lua,
     hasAppVue). State comes from beamngFlight_core (lua/ge/extensions/beamngFlight/core.lua) as 'BeamNGFlightState'
     (30 Hz), the airports list as 'BeamNGFlightAirports' (about 1 Hz). Lua sends SI units; the components show knots,
     feet and ft/min. The theme (Day / Night) is a class on the root that sets the --bnf-* colours.
     Getting Started (shared/welcome.vue, #84): a panel in the middle that opens by itself at each start until the
     player turns it off; it explains the basics. The settings panel (shared/settingsPanel.vue), from the dock's
     SETTINGS: Getting Started, the instruments' places, and the game's UI layouts for flying (shared/layouts.vue).
     Hide / show: the input action beamngFlight_uiToggle (Alt+0) sends 'BeamNGFlightToggleUi' and the instruments go
     away until it comes again (or the UI reloads); everything keeps running underneath. -->
<template>
  <div ref="root" v-show="!hidden" class="bnf-root" :class="'bnf-' + theme">
    <Placed id="pfd" label="PFD" :aspect="500 / 360" :min-vh="16"><Pfd :state="state" /></Placed>
    <Placed id="ap" label="AUTOPILOT" :natural="330" :min-vh="16"><Autopilot :ap="state && state.ap" /></Placed>
    <Placed id="mfd" label="MFD" :aspect="4 / 3" :min-vh="24"><Mfd :state="state" :apt="apt" :theme="theme" /></Placed>
    <Placed id="dock" :aspect="1" :min-vh="2"><Dock :parts="PARTS" /></Placed>
    <Welcome v-if="WELCOME.open && !LAYOUT.editing" />
    <SettingsPanel v-if="PANEL.open && !LAYOUT.editing" :parts="PARTS" />
    <template v-if="LAYOUT.editing">
      <div v-for="(b, i) in LAYOUT.blockers" :key="'b' + i" class="blocker"
        :style="{ left: b.x + 'px', top: b.y + 'px', width: b.w + 'px', height: b.h + 'px' }">
        <span>{{ b.name }}: takes the clicks here</span>
      </div>
      <div v-for="(g, i) in LAYOUT.guides" :key="i" class="guide" :class="g.x !== undefined ? 'gx' : 'gy'"
        :style="g.x !== undefined ? { left: g.x + 'px' } : { top: g.y + 'px' }" />
      <div class="bnf-box editbar">
        <b>EDIT LAYOUT</b>
        <span class="hint">drag to move · corners to resize · Shift: no snapping</span>
        <span class="bnf-btn" :class="{ sure: resetArmed }" title="every instrument back to its default place and size (press twice)"
          @click="reset">{{ resetArmed ? "SURE?" : "RESET" }}</span>
        <span class="bnf-btn done" @click="LAYOUT.editing = false">DONE</span>
      </div>
    </template>
  </div>
</template>

<script setup>
import { ref, shallowRef, computed, watch, onMounted, onBeforeUnmount } from "vue"
import { useEvents } from "@/services/events"
import { BUILD, SETTINGS, hello, setting, applySettings, SYS, WELCOME, WELCOME_OFF, PANEL } from "./shared/common.js"
import { LAYOUT, applyLayout, resetLayout, readScreen, findBlockers } from "./shared/layout.js"
import Placed from "./shared/placed.vue"
import Dock from "./shared/dock.vue"
import Welcome from "./shared/welcome.vue"
import SettingsPanel from "./shared/settingsPanel.vue"
import Pfd from "./pfd/pfd.vue"
import Autopilot from "./autopilot/autopilot.vue"
import Mfd from "./mfd/mfd.vue"
import { startRadio, stopRadio, radioMessage, speechItem, voiceMessage } from "./radio/radio.js"

defineOptions({ inheritAttrs: false })

// the instruments on the dock's taskbar (dock.vue), in its order; each is placed by the layout (shared/layout.js)
const PARTS = [
  { id: "pfd", label: "PFD", name: "primary flight display" },
  { id: "ap", label: "AP", name: "autopilot panel" },
  { id: "mfd", label: "MFD", name: "multi-function display" },
]

// shallow: a new object arrives with every message, nothing inside it changes on its own
const state = shallowRef(null)
const apt = shallowRef({})

const events = useEvents()
let logged = false
events.on("BeamNGFlightState", data => {
  state.value = data || null
  if (!logged) { logged = true; console.log("beamngFlight " + BUILD + ": first state (vue)") }
})
events.on("BeamNGFlightAirports", data => { apt.value = data || {} })
// the radios and what they hear (radio.lua), made into sound by radio/radio.js
events.on("BeamNGFlightRadio", radioMessage)
// spoken items for it, rendered by the speech engine in Lua (speech.lua) when radio.js asked for them
events.on("BeamNGFlightSpeech", speechItem)
// other players' voice on the flight network (net.lua, #155), played on the receiver that hears them
events.on("BeamNGFlightVoice", voiceMessage)
events.on("BeamNGFlightSettings", msg => {
  const values = (msg && msg.values) || {}
  applySettings(msg); applyLayout(values)
  // the Getting Started panel (shared/welcome.vue): opens by itself once per UI load until it's turned off
  WELCOME.off = values[WELCOME_OFF] === true
  if (!WELCOME.decided) { WELCOME.decided = true; if (!WELCOME.off) WELCOME.open = true }
})
const hidden = ref(false)
events.on("BeamNGFlightToggleUi", () => { hidden.value = !hidden.value; if (hidden.value) LAYOUT.editing = false })
// edit mode from the input action beamngFlight_layoutEdit (Alt+9); also from the dock and the settings panel
events.on("BeamNGFlightEditLayout", () => { LAYOUT.editing = !LAYOUT.editing; if (LAYOUT.editing) hidden.value = false })

// RESET in edit mode asks for a second press within a few seconds (as the MFD's CLR)
const resetArmed = ref(false)
let resetTimer = null
function reset() {
  if (!resetArmed.value) { resetArmed.value = true; resetTimer = setTimeout(() => { resetArmed.value = false }, 3000); return }
  clearTimeout(resetTimer); resetArmed.value = false
  resetLayout()
}

// In edit mode our app goes above the other UI apps: an interactive app's frame takes every click in its box, empty
// parts included, so one placed after ours could hide an instrument's handles. Back to the game's order on DONE.
// The other apps' click-taking frames over ours (layout.js findBlockers) are found when edit mode starts and every
// 2 s while it lasts, and shown as zones.
watch(() => LAYOUT.editing, on => {
  const item = root.value && root.value.closest(".overlay-item")
  if (item) item.style.zIndex = on ? "1000" : ""
  LAYOUT.blockers = on ? findBlockers(root.value) : []
})

// the layout is in vh of this window: follow its size (and the game's safe zone, a snap line; also checked every 2 s,
// as the player can change it in the options)
function onResize() { readScreen() }

// "day" or "night": SETTINGS.theme, or with "auto" the game's lighting (state.light, from core_environment); night
// while it's unknown
const theme = computed(() => SETTINGS.theme !== "auto" ? SETTINGS.theme
  : (state.value && state.value.light === "day" ? "day" : "night"))

// Cover the whole screen whatever the app layout saved for us (the game's app frame, .ui-app-host, sets its own place
// and size and clips; an interactive app's frame also takes all clicks), and let clicks through everywhere but the
// instruments.
const root = ref(null)
function cover() {
  const host = root.value && root.value.closest(".ui-app-host")
  if (!host) return
  const st = host.style
  st.position = "fixed"; st.width = "100vw"; st.height = "100vh"
  st.overflow = "visible"; st.pointerEvents = "none"
  // fixed isn't fixed to the window here: an ancestor in the game's apps overlay has a transform, which makes fixed
  // relative to the overlay's frame (inset some px from the window's edges). Shift by what's left over.
  const r = host.getBoundingClientRect()
  if (Math.abs(r.x) > 0.5 || Math.abs(r.y) > 0.5) {
    st.left = (parseFloat(st.left) || 0) - r.x + "px"; st.top = (parseFloat(st.top) || 0) - r.y + "px"
  }
}

let again = null
onMounted(() => {
  window.addEventListener("resize", onResize)
  onResize()
  cover()
  hello(true)
  setting("get")
  startRadio()
  again = setInterval(() => {
    hello(true); cover(); readScreen()   // (a GE Lua reload forgets the app is open)
    if (LAYOUT.editing) LAYOUT.blockers = findBlockers(root.value)
    if (!SYS.versions.game) setting("get")   // (asked before Lua was loaded)
  }, 2000)
})
onBeforeUnmount(() => { clearInterval(again); clearTimeout(resetTimer); window.removeEventListener("resize", onResize); LAYOUT.editing = false; hello(false); stopRadio() })
</script>

<style scoped>
.bnf-root { position: absolute; inset: 0; pointer-events: none; background: transparent; }
.blocker {
  position: absolute; z-index: 5; box-sizing: border-box; border: 1px solid var(--bnf-warn);
  background: repeating-linear-gradient(45deg, rgba(255, 179, 0, 0.16) 0 8px, transparent 8px 16px);
}
.blocker span {
  position: absolute; left: 4px; bottom: 4px; padding: 1px 6px; border-radius: 3px; font: bold 12px sans-serif;
  background: var(--bnf-panel); color: var(--bnf-warn);
}
.guide { position: absolute; background: var(--bnf-bug); opacity: .7; z-index: 20; }
.guide.gx { top: 0; bottom: 0; width: 1px; }
.guide.gy { left: 0; right: 0; height: 1px; }
.editbar {
  position: absolute; top: 1vh; left: 50%; transform: translateX(-50%); z-index: 30;
  display: flex; align-items: center; gap: 10px; white-space: nowrap; border: 1px solid var(--bnf-bug-line);
}
.editbar .hint { color: var(--bnf-dim); font-size: 12px; }
.editbar .bnf-btn { font-weight: bold; padding: 2px 10px; }
.editbar .done { background: var(--bnf-on); border-color: var(--bnf-on-line); color: var(--bnf-on-text); }
.editbar .sure { background: var(--bnf-pending); color: var(--bnf-on-text); }
</style>

<!-- shared by the instruments (not scoped); every class starts with bnf- so nothing of the game's matches -->
<style>
/* themes: the chrome's colours (docs/feature-specs/nav-unit.md "Styling"); components use only these */
.bnf-night {
  --bnf-panel: rgba(10, 12, 16, 0.82); --bnf-text: #eef1f4; --bnf-dim: rgba(238, 241, 244, 0.6);
  --bnf-line: rgba(255, 255, 255, 0.2); --bnf-btn: rgba(255, 255, 255, 0.08); --bnf-sel: rgba(255, 255, 255, 0.12);
  --bnf-bug: #00e5ff; --bnf-bug-bg: rgba(0, 229, 255, 0.10); --bnf-bug-line: rgba(0, 229, 255, 0.45);
  --bnf-dto: #e040fb; --bnf-on: #2e7d32; --bnf-on-line: #66bb6a; --bnf-on-text: #ffffff;
  --bnf-pending: #8d6e00; --bnf-warn: #ffb300;
}
.bnf-day {
  --bnf-panel: rgba(246, 242, 230, 0.93); --bnf-text: #1c2330; --bnf-dim: rgba(28, 35, 48, 0.62);
  --bnf-line: rgba(0, 0, 0, 0.22); --bnf-btn: rgba(0, 0, 0, 0.06); --bnf-sel: rgba(0, 0, 0, 0.08);
  --bnf-bug: #00838f; --bnf-bug-bg: rgba(0, 131, 143, 0.10); --bnf-bug-line: rgba(0, 131, 143, 0.5);
  --bnf-dto: #b0008a; --bnf-on: #2e7d32; --bnf-on-line: #1b5e20; --bnf-on-text: #ffffff;
  --bnf-pending: #b58900; --bnf-warn: #a85f00;
}
.bnf-box {
  pointer-events: auto; box-sizing: border-box; padding: 6px 8px;
  background: var(--bnf-panel); color: var(--bnf-text); border-radius: 4px; font-size: 13px; line-height: 1.3;
}
/* windows in the middle of the screen (settingsPanel.vue, welcome.vue): a head, a body that scrolls, a foot. Hung
   from the top, not centred: a change in their content (a tab, a confirmation) grows them downwards only. */
.bnf-window {
  position: absolute; left: 50%; top: 10vh; transform: translateX(-50%); z-index: 40;
  width: min(40em, 90vw); max-height: 80vh; display: flex; flex-direction: column; padding: 10px 14px;
  border: 1px solid var(--bnf-bug-line);
}
.bnf-window .head { display: flex; align-items: center; margin-bottom: 6px; letter-spacing: .06em; }
.bnf-window .head b { flex: 1; font-size: 18px; }
.bnf-window .body { overflow-y: auto; min-height: 0; flex: 1; }
.bnf-window p { margin: 4px 0; line-height: 1.4; }
.bnf-window h5 { margin: 12px 0 3px; font-size: 15px; letter-spacing: .06em; }
.bnf-window .dim { color: var(--bnf-dim); }
.bnf-window .row { display: flex; align-items: center; gap: 8px; padding: 2px 4px; border-radius: 3px; }
.bnf-window .row .name { flex: 1; }
.bnf-window .tick { display: block; padding: 2px 4px; cursor: pointer; }
.bnf-window .tick input { vertical-align: middle; margin: 0 4px 0 0; }
.bnf-window .bnf-btn { font-weight: bold; padding: 2px 10px; }
.bnf-window .foot { display: flex; align-items: center; justify-content: space-between; margin-top: 10px; padding-top: 8px; border-top: 1px solid var(--bnf-line); }
.bnf-btn {
  display: inline-block; cursor: pointer; user-select: none; text-align: center; border-radius: 3px;
  border: 1px solid var(--bnf-line); background: var(--bnf-btn); padding: 2px 6px; font-size: 12px;
}
</style>
