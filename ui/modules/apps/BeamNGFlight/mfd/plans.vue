<!-- MFD page PLANS: the catalog of saved flight plans ('BeamNGFlightPlans', nav.lua catalog), as real units keep
     stored plans next to the active one: ours (JSON, SAVE) and other programs' plan files saved in the same folder
     (Little Navmap's, tagged LNM: planfiles.lua). A cursor (click a row, or the wheel: mfd.vue) picks a plan for the
     softkeys (LOAD, INV, DEL); the box at the bottom names the active plan for SAVE (empty: its first and last idents). -->
<template>
  <div class="plans">
    <div class="head"><span class="name">NAME</span><span class="route">ROUTE</span><span class="dis">DIS</span></div>
    <div ref="list" class="list">
      <div v-for="(p, i) in plans" :key="p.file || p.name" class="row" :class="{ cur: cursor === i, bad: p.error }" :title="p.route"
        @click="emit('cursor', i)">
        <b class="name"><span v-if="p.source" class="src">{{ p.source }}</span>{{ p.name }}</b>
        <span class="route">{{ p.route }}</span>
        <span class="dis">{{ nm(p.dist) }}</span>
      </div>
      <div v-if="!plans.length" class="empty">no saved plans: build one on FPL, then SAVE here, or save a Little Navmap
        plan (.lnmpln) in the plans folder (HELP)</div>
    </div>
    <div class="code">
      <!-- v-bng-text-input: setCEFTyping on focus / blur, or the game keeps the keystrokes -->
      <input v-model="name" v-bng-text-input type="text" spellcheck="false"
        :placeholder="'save the active plan as: ' + (defaultName || 'a name')" @keydown.enter="emit('save')">
    </div>
  </div>
</template>

<script setup>
import { ref, watch, nextTick } from "vue"
import { vBngTextInput } from "@/common/directives"
import { nm } from "../shared/common.js"

const props = defineProps({
  plans: { type: Array, default: () => [] },
  cursor: { type: Number, default: 0 },
  defaultName: { type: String, default: "" },   // what SAVE uses with the box empty (mfd.vue)
})
const emit = defineEmits(["cursor", "save"])

const name = ref("")
defineExpose({ name: () => name.value.trim(), clear: () => { name.value = "" } })

// keep the cursor's row in view
const list = ref(null)
watch(() => props.cursor, () => nextTick(() => {
  const row = list.value && list.value.children[props.cursor]
  if (row && row.scrollIntoView) row.scrollIntoView({ block: "nearest" })
}))
</script>

<style scoped>
.plans { display: flex; flex-direction: column; height: 100%; }
.list { flex: 1; min-height: 0; overflow-y: auto; }
.head, .row { display: flex; gap: 6px; padding: 1px 4px; font-size: 12px; }
.head { color: var(--bnf-dim); font-size: 11px; letter-spacing: .06em; }
.row { cursor: pointer; border-radius: 3px; }
.row:hover { background: var(--bnf-sel); }
.row.cur { background: var(--bnf-bug-bg); box-shadow: inset 0 0 0 1px var(--bnf-bug-line), inset 3px 0 0 var(--bnf-bug); }
.name { width: 110px; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
.route { flex: 1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; opacity: .85; }
.dis { width: 44px; text-align: right; }
.src { color: var(--bnf-dim); font-size: 10px; margin-right: 4px; }
.row.bad { color: var(--bnf-dim); }
.empty { color: var(--bnf-dim); padding: 8px 4px; font-size: 12px; }
.code { display: flex; padding-top: 4px; }
.code input {
  flex: 1; min-width: 0; background: var(--bnf-btn); color: var(--bnf-text); border: 1px solid var(--bnf-line);
  border-radius: 3px; padding: 3px 6px; font-size: 12px;
}
</style>
