<!-- MFD page DTO: the active direct-to (bearing, distance, ETA) and a box for a code (ident, ICAO, IATA or GPS);
     Enter or the ENTER softkey (mfd.vue calls enter()) goes direct to it. -->
<template>
  <div class="dto-page">
    <div class="label">ACTIVE</div>
    <div v-if="dto" class="active">
      <div class="target"><b>{{ dto.ident }}</b> <span class="name">{{ dto.name }}</span></div>
      <div class="nums">
        <span><i>BRG</i> {{ brgText(dto.brg) }}</span>
        <span><i>DIS</i> {{ nm(dto.dist) }} nm</span>
        <span><i>ETA</i> {{ eta(dto.eta) }}</span>
      </div>
    </div>
    <div v-else class="none">no direct-to</div>
    <div class="label">GO DIRECT TO</div>
    <div class="code">
      <!-- v-bng-text-input: setCEFTyping on focus / blur, or the game keeps the keystrokes -->
      <input v-model="code" v-bng-text-input type="text" placeholder="ident, ICAO or IATA" spellcheck="false" @keydown.enter="enter">
    </div>
  </div>
</template>

<script setup>
import { ref } from "vue"
import { vBngTextInput } from "@/common/directives"
import { nm, eta, brgText } from "../shared/common.js"

defineProps({ dto: { type: Object, default: null } })
const emit = defineEmits(["dto"])

const code = ref("")
function enter() {
  const c = code.value.trim()
  if (c) emit("dto", c)
}
defineExpose({ enter })
</script>

<style scoped>
.label { font-size: 11px; letter-spacing: .08em; color: var(--bnf-dim); margin-top: 6px; }
.label:first-child { margin-top: 0; }
.active { color: var(--bnf-dto); font-weight: bold; margin-top: 2px; }
.target { font-size: 15px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.target .name { font-weight: normal; font-size: 12px; }
.nums { display: flex; gap: 14px; margin-top: 3px; }
.nums i { font-style: normal; font-weight: normal; font-size: 11px; color: var(--bnf-dim); }
.none { color: var(--bnf-dim); margin-top: 2px; }
.code { display: flex; margin-top: 3px; }
.code input {
  flex: 1; min-width: 0; background: var(--bnf-btn); color: var(--bnf-text); border: 1px solid var(--bnf-line);
  border-radius: 3px; padding: 3px 6px; font-size: 13px; text-transform: uppercase;
}
</style>
