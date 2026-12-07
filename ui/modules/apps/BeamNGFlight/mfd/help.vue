<!-- MFD page HELP: a short reference in the unit (the default keys, one line per page and per autopilot mode, the
     first-time setup), as real units carry a quick reference. The full player guide is docs/guide/ on GitHub: each
     section's "guide" link and the GUIDE softkey (mfd.vue) copy its page's address to paste into a browser (openGuide:
     the game won't open github.com itself).
     Hand-written: keep it in step with docs/guide/ when either changes. The wheel scrolls it (mfd.vue).
     LATER: the keys as the player has bound them, not our defaults (#52). -->
<template>
  <div class="help">
    <p class="dim">Player guide: {{ GUIDE_URL }}README.md. A "guide" link copies its page's address.</p>

    <section>
      <h3>FIRST TIME <a @click="openGuide('getting-started')">guide</a></h3>
      <p><b>Radar altimeter:</b> parked on level ground, SYS → ZERO RA. Once per plane model; until then RA reads amber.</p>
      <p><b>Plane without a profile:</b> the autopilot flies HDG and NAV, not ALT, VS or FLC.
        <a @click="openGuide('planes')">Planes</a></p>
    </section>

    <section>
      <h3>KEYS <a @click="openGuide('controls')">guide</a></h3>
      <div v-for="k in KEYS" :key="k[0]" class="row"><b class="key">{{ k[0] }}</b><span>{{ k[1] }}</span></div>
      <p class="dim">Defaults; rebind in Options → Controls (search "BeamNG.Flight"). NAV and SPD have no key.</p>
    </section>

    <section>
      <h3>MOUSE</h3>
      <p>Scroll wheel = the knob: over the page tabs it changes page, over a list it moves the cursor, over the map it
        sets the range, over an autopilot bug it changes the bug. Right-click the map drops a pick.</p>
    </section>

    <section>
      <h3>PAGES <a @click="openGuide('mfd')">guide</a></h3>
      <div v-for="p in PAGES" :key="p[0]" class="row"><b class="key">{{ p[0] }}</b><span>{{ p[1] }}</span></div>
    </section>

    <section>
      <h3>AUTOPILOT <a @click="openGuide('autopilot')">guide</a></h3>
      <div v-for="m in MODES" :key="m[0]" class="row"><b class="key">{{ m[0] }}</b><span>{{ m[1] }}</span></div>
      <p><b>To change altitude:</b> set the ALT bug first, then VS or FLC; it levels off at the bug.</p>
      <p class="dim">Green on the PFD: active. White: armed (takes over by itself). Stick input disconnects.</p>
    </section>

    <section>
      <h3>PROBLEMS <a @click="openGuide('troubleshooting')">guide</a></h3>
      <p>The PFD's bottom line shows each data source: green ok, amber inactive (with why), red error. Versions for a
        bug report: SYS → STATUS.</p>
    </section>
  </div>
</template>

<script setup>
import { openGuide, GUIDE_URL } from "../shared/common.js"

// the default bindings (settings/inputmaps/keyboard_beamngFlight.json)
const KEYS = [
  ["Alt+0", "hide / show the instruments"],
  ["Alt+1", "autopilot on / off"],
  ["Alt+2 3 4 5", "HDG, ALT, VS, FLC"],
  ["Alt+H / J", "heading bug −5° / +5°"],
  ["Alt+PgDn / PgUp", "altitude bug −100 / +100 ft"],
  ["Alt+End / Home", "VS bug −100 / +100 fpm"],
]
const PAGES = [
  ["MAP", "moving map; click to pick a point, then DTO / +FPL / INS"],
  ["FPL", "the flight plan: type an ident or lat lon to add"],
  ["PLANS", "saved plans: SAVE, LOAD, INV (the way back)"],
  ["NRST", "nearest airports; double-click: direct-to"],
  ["DTO", "direct-to: type a code; HDG sets the heading bug"],
  ["INFO", "an airport's details and runways"],
  ["UTIL", "timers: generic, flight, departure"],
  ["SYS", "settings, radar altimeter zero, versions"],
]
const MODES = [
  ["ROL / PIT", "on engaging: wings level, pitch held"],
  ["HDG", "turn to the heading bug"],
  ["NAV", "follow the active leg; far off it arms: fly an intercept with HDG"],
  ["ALT", "hold the altitude where pressed"],
  ["VS", "climb / descend at the VS bug"],
  ["FLC", "climb / descend holding the speed bug"],
  ["SPD", "auto-throttle to the speed bug; moving the throttle cancels"],
]
</script>

<style scoped>
.help { font-size: 12px; line-height: 1.45; }
section { margin-bottom: 10px; }
h3 { margin: 0 0 4px; font-size: 13px; letter-spacing: .06em; display: flex; justify-content: space-between; }
h3 a { font-size: 11px; font-weight: normal; letter-spacing: 0; }
a { color: var(--bnf-bug); cursor: pointer; text-decoration: underline; }
p { margin: 3px 0; }
.row { display: flex; gap: 8px; }
.key { flex: 0 0 9em; }
.dim { color: var(--bnf-dim); }
p.dim:first-child { word-break: break-all; margin-bottom: 8px; }
</style>
