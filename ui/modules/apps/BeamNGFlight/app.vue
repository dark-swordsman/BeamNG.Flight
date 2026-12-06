<!-- BeamNG.Flight: all flight instruments in one app that covers the screen (transparent; only the instruments take
     clicks). Each instrument is its own component, placed by LAYOUT:
       PFD        pfd/pfd.vue              the flight state on a canvas
       autopilot  autopilot/autopilot.vue  the AP panel
       MFD        mfd/mfd.vue              pages (mfd/map.vue, fpl.vue, ...: MAP, FPL, PLANS, NRST, DTO, INFO, SYS, HELP)
                                           and softkeys
     shared/: settings, units, formatting and calls into Lua (common.js), the map's styles (mapStyle.js).
     The game uses this file instead of app.js because it sits next to app.json (lua/ge/extensions/ui/apps.lua,
     hasAppVue). State comes from beamngFlight_core (lua/ge/extensions/beamngFlight/core.lua) as 'BeamNGFlightState'
     (30 Hz), the airports list as 'BeamNGFlightAirports' (about 1 Hz). Lua sends SI units; the components show knots,
     feet and ft/min. The theme (Day / Night) is a class on the root that sets the --bnf-* colours.
     Hide / show: the input action beamngFlight_uiToggle (Alt+0) sends 'BeamNGFlightToggleUi' and the instruments go
     away until it comes again (or the UI reloads); everything keeps running underneath. -->
<template>
  <div ref="root" v-show="!hidden" class="bnf-root" :class="'bnf-' + theme">
    <Pfd :state="state" class="bnf-place" :style="LAYOUT.pfd" />
    <Autopilot :ap="state && state.ap" class="bnf-place" :style="LAYOUT.ap" />
    <Mfd :state="state" :apt="apt" :theme="theme" class="bnf-place" :style="LAYOUT.mfd" />
  </div>
</template>

<script setup>
import { ref, shallowRef, computed, onMounted, onBeforeUnmount } from "vue"
import { useEvents } from "@/services/events"
import { BUILD, SETTINGS, hello, setting, applySettings, SYS } from "./shared/common.js"
import Pfd from "./pfd/pfd.vue"
import Autopilot from "./autopilot/autopilot.vue"
import Mfd from "./mfd/mfd.vue"

defineOptions({ inheritAttrs: false })

// where each instrument sits on the screen (CSS); the PFD keeps its 500:360 shape. Follows the SYS page's sizes.
const LAYOUT = computed(() => {
  const PFD_H = SETTINGS.pfdHeightVh + "vh", PFD_W = "calc(" + PFD_H + " * 500 / 360)"
  const MFD_H = SETTINGS.mfdHeightVh + "vh"
  return {
    pfd: { left: "50%", bottom: "1vh", height: PFD_H, width: PFD_W, transform: "translateX(-50%)" },
    ap: { bottom: "1vh", right: "calc(50% + " + PFD_W + " / 2 + 12px)", width: "330px" },
    mfd: { top: "1vh", right: "1vh", height: MFD_H, width: "calc(" + MFD_H + " * 4 / 3)" },
  }
})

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
events.on("BeamNGFlightSettings", applySettings)
const hidden = ref(false)
events.on("BeamNGFlightToggleUi", () => { hidden.value = !hidden.value })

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
  st.position = "fixed"; st.left = "0"; st.top = "0"; st.width = "100vw"; st.height = "100vh"
  st.overflow = "visible"; st.pointerEvents = "none"
}

let again = null
onMounted(() => {
  cover()
  hello(true)
  setting("get")
  again = setInterval(() => {
    hello(true); cover()   // (a GE Lua reload forgets the app is open)
    if (!SYS.versions.game) setting("get")   // (asked before Lua was loaded)
  }, 2000)
})
onBeforeUnmount(() => { clearInterval(again); hello(false) })
</script>

<style scoped>
.bnf-root { position: fixed; inset: 0; pointer-events: none; background: transparent; }
.bnf-place { position: absolute; }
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
.bnf-btn {
  display: inline-block; cursor: pointer; user-select: none; text-align: center; border-radius: 3px;
  border: 1px solid var(--bnf-line); background: var(--bnf-btn); padding: 2px 6px; font-size: 12px;
}
</style>
