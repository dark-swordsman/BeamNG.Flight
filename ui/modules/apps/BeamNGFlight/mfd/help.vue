<!-- MFD page HELP: a short reference in the unit (the default keys, one line per page and per autopilot mode, the
     first-time setup), as real units carry a quick reference. The full player guide is docs/guide/ on GitHub: its
     address shows at the top as plain text in a box, to type or copy (the game won't open it: GUIDE_URL, #75).
     Hand-written: keep it in step with docs/guide/ when either changes. The wheel scrolls it (mfd.vue).
     LATER: the keys as the player has bound them, not our defaults (#52). -->
<template>
  <div class="help">
    <div class="guide"><span class="dim">Player guide</span><div class="url">{{ GUIDE_URL }}</div></div>

    <section>
      <h3>FIRST TIME</h3>
      <p><b>Radar altimeter:</b> parked on level ground, SYS → ZERO RA. Once per plane model; until then RA reads amber.</p>
      <p><b>Plane without a profile:</b> the autopilot flies HDG and NAV, not ALT, VS or FLC (guide: planes).</p>
    </section>

    <section>
      <h3>KEYS</h3>
      <div v-for="k in KEYS" :key="k[0]" class="row"><b class="key">{{ k[0] }}</b><span>{{ k[1] }}</span></div>
      <p class="dim">Defaults; rebind in Options → Controls (search "BeamNG.Flight"). NAV and SPD have no key.</p>
    </section>

    <section>
      <h3>MOUSE</h3>
      <p>Scroll wheel = the knob: over the page tabs it changes page, over a list it moves the cursor, over the map it
        sets the range, over an autopilot bug it changes the bug. Right-click the map drops a pick.</p>
    </section>

    <section>
      <h3>PAGES</h3>
      <div v-for="p in PAGES" :key="p[0]" class="row"><b class="key">{{ p[0] }}</b><span>{{ p[1] }}</span></div>
    </section>

    <section>
      <h3>AUTOPILOT</h3>
      <div v-for="m in MODES" :key="m[0]" class="row"><b class="key">{{ m[0] }}</b><span>{{ m[1] }}</span></div>
      <p><b>To change altitude:</b> set the ALT bug first, then VS or FLC; it levels off at the bug.</p>
      <p class="dim">Green on the PFD: active. White: armed (takes over by itself). Stick input disconnects.</p>
    </section>

    <section>
      <h3>PROBLEMS</h3>
      <p>The PFD's bottom line shows each data source: green ok, amber inactive (with why), red error. Versions for a
        bug report: SYS → STATUS.</p>
    </section>
  </div>
</template>

<script setup>
import { GUIDE_URL } from "../shared/common.js"

// the default bindings (settings/inputmaps/keyboard_beamngFlight.json)
const KEYS = [
  ["Alt+0", "hide / show the instruments"],
  ["Alt+9", "edit the layout (also: the plane icon, SYS)"],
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
h3 { margin: 0 0 4px; font-size: 13px; letter-spacing: .06em; }
/* the guide's address: plain text in a box (not styled as a link: clicking it does nothing), selectable */
.guide { margin-bottom: 10px; }
.url { margin-top: 2px; padding: 3px 6px; background: var(--bnf-btn); border: 1px solid var(--bnf-line); border-radius: 3px;
  word-break: break-all; user-select: text; }
p { margin: 3px 0; }
.row { display: flex; gap: 8px; }
.key { flex: 0 0 9em; }
.dim { color: var(--bnf-dim); }
</style>
