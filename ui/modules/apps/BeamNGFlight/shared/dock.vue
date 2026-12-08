<!-- The dock (#9): BeamNG.Flight's own small icon on the screen (the logo in one colour, docs/images/logo-mono.svg).
     A click opens a bar beside it, like a taskbar: a tab per instrument (lit: shown; dim: minimized; a click on it
     switches), EDIT LAYOUT, which starts edit mode (placed.vue), and SETTINGS, the settings panel (settingsPanel.vue). Another click on the icon closes the bar. The bar opens towards the middle of the screen, so it
     stays on screen wherever the icon is put. The icon is a placed part itself (id "dock"), moved in edit mode. -->
<template>
  <div class="bnf-dock">
    <span class="icon" :class="{ open }" title="BeamNG.Flight: instruments and layout" @click="open = !open">
      <!-- (the logo's body as a mask, its stripes cut out; the rect takes the icon's colour) -->
      <svg viewBox="0 0 2048 2048"><mask id="bnf-logo-mask"><path fill="#fff" :d="LOGO_BODY" /><path fill="#000" :d="LOGO_STRIPES" /></mask>
        <rect width="2048" height="2048" mask="url(#bnf-logo-mask)" /></svg>
    </span>
    <div v-if="open" class="bar bnf-box" :class="side">
      <span v-for="p in parts" :key="p.id" class="bnf-btn tab" :class="{ on: !LAYOUT.items[p.id].min }"
        :title="(LAYOUT.items[p.id].min ? 'show the ' : 'minimize the ') + p.name" @click="toggle(p.id)">{{ p.label }}</span>
      <span class="sep" />
      <span class="bnf-btn tab" :class="{ on: LAYOUT.editing }" title="move and resize the instruments (Alt+9)"
        @click="LAYOUT.editing = !LAYOUT.editing">EDIT LAYOUT</span>
      <span class="bnf-btn tab" :class="{ on: PANEL.open }" title="BeamNG.Flight's settings: Getting Started, the instruments, the game's UI layouts"
        @click="PANEL.open = !PANEL.open; open = false">SETTINGS</span>
    </div>
  </div>
</template>

<script setup>
import { ref, computed } from "vue"
import { LAYOUT, saveLayout } from "./layout.js"
import { PANEL } from "./common.js"

// the logo (docs/images/logo.svg, dark's plane): its orange parts, and its black stripes
const LOGO_BODY = "M1087.356 658.574 C987.551 586.91 433.101 373.756 341.824 353.193 C317.085 390.912 299.265 431.842 286.243 473.735 C533.119 698.469 775.352 849.72 947.513 987.334 C1037.925 896.905 1058.497 776.771 1087.356 658.574 Z M875.011 749.358 C917.802 637.982 984.447 573.827 1081.509 519.239 C1202.252 451.332 1186.279 461.423 1314.312 388.594 C1337.425 375.446 1439.287 297.344 1467.84 301.769 C1499.526 306.68 1519.558 322.266 1520.278 355.905 C1520.642 372.916 1449.391 564.672 1396.683 644.228 C1303.072 785.52 1184.432 932.712 1069.682 1051.457 C879.726 1248.027 901.217 1240.663 698.717 1423.983 C579.457 1531.947 365.166 1762.898 338.789 1745.479 C259.579 1693.168 52.115 1519.115 69.238 1489.57 C100.133 1436.263 159.358 1339.27 171.599 1349.75 C445.186 1583.983 573.656 1292.829 657.274 1196.143 C750.556 1088.283 803.261 974.913 843.683 844.404 C852.084 817.283 864.794 775.949 875.011 749.358 Z M1182.296 714.497 C1319.249 759.611 1898.632 1121.583 1979.762 1189.919 C1959.282 1234.503 1931.032 1274.902 1898.632 1311.637 C1513.3 1228.62 1203.155 1105.472 953.182 1036.078 C981.51 901.687 1085.62 811.173 1182.296 714.497 Z M332.168 1512.108 C298.858 1480.614 107.856 1379.532 75.945 1368.695 C65.903 1383.05 58.227 1398.887 52.232 1415.246 C133.1 1512.111 214.676 1579.49 271.685 1639.408 C306.86 1605.886 318.067 1558.491 332.168 1512.108 Z M364.249 1537.176 C411.671 1559.133 606.781 1720.375 633.534 1750.003 C624.791 1767.223 613.41 1782.548 600.665 1796.29 C465.827 1752.052 359.112 1693.946 272.140 1659.041 C286.573 1606.174 326.639 1573.013 364.249 1537.176 Z"
const LOGO_STRIPES = "M527.123 540.43 C698.422 650.63 909.276 778.732 1001.951 847.204 C992.078 898.55 969.793 946.905 935.406 986.426 C766.268 867.848 666.871 791.753 477.124 635.822 C488.034 601.325 504.526 568.748 527.123 540.43 Z M1012.582 596.308 C1088.155 531.213 1259.719 449.251 1322.446 413.894 C1351.06 416.49 1382.804 431.227 1404.472 451.229 C1355.838 537.074 1266.719 680.214 1229.943 714.497 C1221.173 653.79 1095.585 596.308 1012.582 596.308 Z M1655.28 1142.602 C1466.472 1066.189 1240.23 967.782 1130.85 931.545 C1094.592 969.218 1067.935 1015.307 1055.473 1066.189 C1249.88 1136.007 1369.363 1173.339 1606.172 1238.457 C1628.066 1209.651 1645.173 1177.393 1655.28 1142.602 Z"

defineProps({ parts: { type: Array, default: () => [] } })   // [{ id, label, name }]

const open = ref(false)

// open to the right from an icon in the screen's left half, else to the left (from its layout entry: anchored right,
// or centred and right of the middle)
const side = computed(() => {
  const e = LAYOUT.items.dock
  return e.ax === "r" || (e.ax === "c" && e.x > 0) ? "left" : "right"
})

function toggle(id) {
  LAYOUT.items[id].min = !LAYOUT.items[id].min
  saveLayout()
}
</script>

<style scoped>
.bnf-dock { position: relative; }
.icon {
  pointer-events: auto; cursor: pointer; display: flex; align-items: center; justify-content: center;
  width: 100%; height: 100%; box-sizing: border-box; border-radius: 22%;
  background: var(--bnf-panel); border: 1px solid var(--bnf-line);
}
.icon.open { border-color: var(--bnf-bug-line); box-shadow: inset 0 0 0 1px var(--bnf-bug-line); }
.icon svg { width: 80%; height: 80%; fill: var(--bnf-text); }
.icon.open svg { fill: var(--bnf-bug); }
.bar {
  position: absolute; top: 50%; transform: translateY(-50%); display: flex; align-items: center; gap: 4px;
  white-space: nowrap; padding: 4px 6px;
}
.bar.right { left: calc(100% + 6px); }
.bar.left { right: calc(100% + 6px); }
.tab { font-weight: bold; color: var(--bnf-dim); }
.tab.on { color: var(--bnf-text); background: var(--bnf-sel); box-shadow: inset 0 -2px 0 var(--bnf-bug); }
.sep { width: 1px; align-self: stretch; background: var(--bnf-line); margin: 0 2px; }
</style>
