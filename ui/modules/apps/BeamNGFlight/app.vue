<!-- BeamNG.Flight: all flight instruments in one app that covers the screen (transparent; only the instruments take
     clicks). Each instrument is its own component, placed by LAYOUT:
       PFD        pfd.vue        the flight state on a canvas
       autopilot  autopilot.vue  the AP panel
       airports   airports.vue   the nearest airports and direct-to
     The game uses this file instead of app.js because it sits next to app.json (lua/ge/extensions/ui/apps.lua,
     hasAppVue). State comes from beamngFlight_core (lua/ge/extensions/beamngFlight/core.lua) as 'BeamNGFlightState'
     (30 Hz), the airports list as 'BeamNGFlightAirports' (about 1 Hz). Lua sends SI units; the components show knots,
     feet and ft/min. -->
<template>
  <div ref="root" class="bnf-root">
    <Pfd :state="state" class="bnf-place" :style="LAYOUT.pfd" />
    <Autopilot :ap="state && state.ap" class="bnf-place" :style="LAYOUT.ap" />
    <Airports :apt="apt" :dto="state && state.dto" class="bnf-place" :style="LAYOUT.apt" />
  </div>
</template>

<script setup>
import { ref, shallowRef, onMounted, onBeforeUnmount } from "vue"
import { useEvents } from "@/services/events"
import { BUILD, SETTINGS, hello } from "./common.js"
import Pfd from "./pfd.vue"
import Autopilot from "./autopilot.vue"
import Airports from "./airports.vue"

defineOptions({ inheritAttrs: false })

// where each instrument sits on the screen (CSS); the PFD keeps its 500:360 shape
const PFD_H = SETTINGS.pfdHeightVh + "vh", PFD_W = "calc(" + PFD_H + " * 500 / 360)"
const LAYOUT = {
  pfd: { left: "50%", bottom: "1vh", height: PFD_H, width: PFD_W, transform: "translateX(-50%)" },
  ap: { bottom: "1vh", right: "calc(50% + " + PFD_W + " / 2 + 12px)", width: "330px" },
  apt: { bottom: "1vh", left: "calc(50% + " + PFD_W + " / 2 + 12px)", width: "330px" },
}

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
  again = setInterval(() => { hello(true); cover() }, 2000)   // (a GE Lua reload forgets the app is open)
})
onBeforeUnmount(() => { clearInterval(again); hello(false) })
</script>

<style scoped>
.bnf-root { position: fixed; inset: 0; pointer-events: none; background: transparent; }
.bnf-place { position: absolute; }
</style>

<!-- shared by the instruments (not scoped); every class starts with bnf- so nothing of the game's matches -->
<style>
.bnf-box {
  pointer-events: auto; box-sizing: border-box; padding: 6px 8px;
  background: rgba(10, 12, 16, 0.82); color: #eef1f4; border-radius: 4px; font-size: 13px; line-height: 1.3;
}
.bnf-btn {
  display: inline-block; cursor: pointer; user-select: none; text-align: center; border-radius: 3px;
  border: 1px solid rgba(255, 255, 255, 0.2); background: rgba(255, 255, 255, 0.08); padding: 2px 6px; font-size: 12px;
}
</style>
