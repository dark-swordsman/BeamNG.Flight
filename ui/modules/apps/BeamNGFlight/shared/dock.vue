<!-- The dock (#9): BeamNG.Flight's own small icon on the screen. A click opens a bar beside it, like a taskbar: a tab
     per instrument (lit: shown; dim: minimized; a click on it switches) and EDIT LAYOUT, which starts edit mode
     (placed.vue). Another click on the icon closes the bar. The bar opens towards the middle of the screen, so it
     stays on screen wherever the icon is put. The icon is a placed part itself (id "dock"), moved in edit mode. -->
<template>
  <div class="bnf-dock">
    <span class="icon" :class="{ open }" title="BeamNG.Flight: instruments and layout" @click="open = !open">
      <svg viewBox="0 0 24 24"><path d="M21 16v-2l-8-5V3.5a1.5 1.5 0 0 0-3 0V9l-8 5v2l8-2.5V19l-2 1.5V22l3.5-1 3.5 1v-1.5L13 19v-5.5z" /></svg>
    </span>
    <div v-if="open" class="bar bnf-box" :class="side">
      <span v-for="p in parts" :key="p.id" class="bnf-btn tab" :class="{ on: !LAYOUT.items[p.id].min }"
        :title="(LAYOUT.items[p.id].min ? 'show the ' : 'minimize the ') + p.name" @click="toggle(p.id)">{{ p.label }}</span>
      <span class="sep" />
      <span class="bnf-btn tab" :class="{ on: LAYOUT.editing }" title="move and resize the instruments (Alt+9)"
        @click="LAYOUT.editing = !LAYOUT.editing">EDIT LAYOUT</span>
    </div>
  </div>
</template>

<script setup>
import { ref, computed } from "vue"
import { LAYOUT, saveLayout } from "./layout.js"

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
.icon svg { width: 70%; height: 70%; fill: var(--bnf-text); }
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
