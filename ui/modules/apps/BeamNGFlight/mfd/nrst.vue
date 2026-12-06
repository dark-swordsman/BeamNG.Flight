<!-- MFD page NRST: the nearest airports (Lua's list, about once a second). Click selects (the softkeys act on the
     selection), double-click goes direct to it; the wheel moves the selection (mfd.vue). Double-clicks are two clicks
     on one row within DOUBLE_MS, timed here: the game's UI doesn't deliver the browser's dblclick (it times its own too,
     ui-vue/src/common/directives/BngDoubleClick.js). -->
<template>
  <div class="nrst">
    <div v-if="!list.length" class="empty">no airports</div>
    <div v-for="a in list" :key="a.ident" class="airport"
      :class="{ sel: a.ident === selected, active: dto && dto.ident === a.ident }"
      :title="a.name + (a.city ? ' (' + a.city + ')' : '') + ': double-click to go direct'"
      @click="click(a.ident)">
      <b class="ident">{{ a.ident }}</b>
      <span class="name">{{ a.name }}</span>
      <span class="dist">{{ nm(a.dist) }} nm</span>
      <span class="brg">{{ brgText(a.brg) }}</span>
      <span class="rwy">{{ a.rwyFt ? a.rwyFt + "'" : (a.kind === "heliport" ? "H" : "") }}</span>
    </div>
  </div>
</template>

<script setup>
import { nm, brgText } from "../shared/common.js"

defineProps({
  list: { type: Array, default: () => [] },
  selected: { type: String, default: null },
  dto: { type: Object, default: null },
})
const emit = defineEmits(["select", "dto"])

const DOUBLE_MS = 400
let last = { ident: null, at: 0 }
function click(ident) {
  const now = Date.now()
  if (last.ident === ident && now - last.at < DOUBLE_MS) { emit("dto", ident); last = { ident: null, at: 0 }; return }
  last = { ident, at: now }
  emit("select", ident)
}
</script>

<style scoped>
.empty { color: var(--bnf-dim); text-align: center; margin-top: 2em; }
.airport { display: flex; gap: 6px; padding: 2px 4px; cursor: pointer; font-size: 12px; border-radius: 3px; }
.airport:hover { background: var(--bnf-sel); }
.airport.sel { background: var(--bnf-bug-bg); box-shadow: inset 0 0 0 1px var(--bnf-bug-line), inset 3px 0 0 var(--bnf-bug); }
.airport.active { color: var(--bnf-dto); }
.ident { width: 58px; overflow: hidden; }
.name { flex: 1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; opacity: .85; }
.dist { width: 52px; text-align: right; }
.brg { width: 34px; text-align: right; }
.rwy { width: 46px; text-align: right; opacity: .7; }
</style>
