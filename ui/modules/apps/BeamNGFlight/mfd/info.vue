<!-- MFD page INFO: one airport in full ('BeamNGFlightAirportInfo', from airports.get in Lua): codes, place,
     elevation, position, bearing and distance from the plane (worked out here, so they stay live), runways, radio
     frequencies (weather first, then in the order a departure uses them; docs/references/radios.md). -->
<template>
  <div class="info">
    <div v-if="!info" class="empty">no airport</div>
    <div v-else-if="info.error" class="empty">{{ info.error }}</div>
    <template v-else>
      <div class="title" :class="{ active: dto && dto.ident === info.ident }"><b>{{ info.ident }}</b> {{ info.name }}</div>
      <div class="line dim">{{ [info.city, info.country, kindText].filter(Boolean).join(" · ") }}</div>
      <div class="line dim">{{ codes }}</div>
      <div class="grid">
        <span><i>ELEV</i> {{ num(info.elevFt) ? Math.round(info.elevFt) + " ft" : "---" }}</span>
        <span><i>POS</i> {{ pos }}</span>
        <span><i>BRG</i> {{ brgText(fromPlane.brg) }}</span>
        <span><i>DIS</i> {{ nm(fromPlane.dist) }} nm</span>
      </div>
      <div class="label">RUNWAYS</div>
      <div v-if="!runways.length" class="dim">none listed</div>
      <div v-for="(r, i) in runways" :key="i" class="rwy">
        <b class="ids">{{ r.ids }}</b>
        <span class="size">{{ r.size }}</span>
        <span class="surf">{{ r.surface }}</span>
        <span class="lit">{{ r.lighted ? "lit" : "" }}</span>
      </div>
      <div class="label">FREQUENCIES</div>
      <div v-if="!freqs.length" class="dim">none listed</div>
      <!-- a click puts one in COM 1's standby (RADIO page), like a real unit's database lookup -->
      <div v-for="(f, i) in freqs" :key="'f' + i" class="frq" :class="{ tune: f.com }"
        :title="f.com ? 'put it in COM 1 standby' : ''" @click="f.com && radio('standby', f.khz)">
        <b class="ftype">{{ f.type }}</b>
        <span class="mhz">{{ f.mhz }}</span>
        <span class="fname">{{ f.name }}</span>
      </div>
    </template>
  </div>
</template>

<script setup>
import { computed } from "vue"
import { num, arr, nm, brgText, distance, bearing, radio } from "../shared/common.js"

const props = defineProps({
  info: { type: Object, default: null },
  fields: { type: Object, default: () => ({}) },
  dto: { type: Object, default: null },
})

const kindText = computed(() => (props.info.kind || "").replace(/_/g, " "))
const codes = computed(() => {
  const i = props.info
  return [["ICAO", i.icao], ["IATA", i.iata], ["GPS", i.gps]].filter(c => c[1]).map(c => c[0] + " " + c[1]).join("  ")
})
function deg(v, pos, neg) { return num(v) ? Math.abs(v).toFixed(4) + "° " + (v >= 0 ? pos : neg) : "---" }
const pos = computed(() => deg(props.info.lat, "N", "S") + " " + deg(props.info.lon, "E", "W"))
const fromPlane = computed(() => {
  const f = props.fields, i = props.info
  if (!(num(f.lat) && num(f.lon) && num(i.lat) && num(i.lon))) return {}
  return { dist: distance(f.lat, f.lon, i.lat, i.lon), brg: bearing(f.lat, f.lon, i.lat, i.lon) }
})
// longest first; "17L/35R  10002 x 100 ft"
const runways = computed(() => arr(props.info.runways)
  .slice().sort((a, b) => (b.lengthFt || 0) - (a.lengthFt || 0))
  .map(r => {
    const ends = arr(r.ends)
    return {
      ids: ends.map(e => e && e.ident).filter(Boolean).join("/") || "?",
      size: (num(r.lengthFt) ? Math.round(r.lengthFt) : "?") + (num(r.widthFt) ? " x " + Math.round(r.widthFt) : "") + " ft",
      surface: r.surface || "",
      lighted: r.lighted,
    }
  }))

// Frequencies: weather broadcasts first (what you listen to before calling anyone), then clearance, ground, tower,
// the common traffic frequencies of untowered fields, departure and approach; other types after, in the data's
// order. Our choice: the COM guide in docs/references/radios.md (3.2.3) lists them by type but sets no order.
// Types are OurAirports' free text, so a few spellings map to one place.
const FREQ_ORDER = ["ATIS", "AWOS", "ASOS", "AFIS", "CLD", "CLNC", "DEL", "GND", "TWR", "TOWER", "CTAF", "UNIC",
  "UNICOM", "A/G", "A/D", "DEP", "APP"]
function freqRank(t) { const i = FREQ_ORDER.indexOf(t); return i < 0 ? FREQ_ORDER.length : i }
// "118.075" from 118075 kHz
function mhz(khz) { return num(khz) ? (khz / 1000).toFixed(3) : "---" }
const freqs = computed(() => arr(props.info.freqs)
  .map((f, i) => ({ f, i }))
  .sort((a, b) => freqRank(a.f.type) - freqRank(b.f.type) || a.i - b.i)
  .map(({ f }) => ({
    type: f.type || "?",
    mhz: mhz(f.khz), khz: f.khz,
    com: num(f.khz) && f.khz >= 118000 && f.khz <= 136990,   // (the COM band: radio.lua)
    // (often just the type again: "CTAF", "TWR")
    name: f.name && f.name.toUpperCase() !== (f.type || "").toUpperCase() ? f.name : "",
  })))
</script>

<style scoped>
.empty { color: var(--bnf-dim); text-align: center; margin-top: 2em; }
.title { font-size: 15px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.title.active { color: var(--bnf-dto); }
.line { font-size: 12px; margin-top: 1px; }
.dim { color: var(--bnf-dim); }
.grid { display: grid; grid-template-columns: auto 1fr; gap: 2px 14px; margin-top: 5px; font-size: 12px; }
i { font-style: normal; font-size: 11px; color: var(--bnf-dim); margin-right: 3px; }
.label { font-size: 11px; letter-spacing: .08em; color: var(--bnf-dim); margin-top: 8px; }
.rwy { display: flex; gap: 8px; font-size: 12px; margin-top: 2px; }
.ids { width: 76px; }
.size { width: 110px; }
.surf { flex: 1; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; opacity: .85; }
.lit { width: 22px; opacity: .7; }
.frq { display: flex; gap: 8px; font-size: 12px; margin-top: 2px; }
.frq.tune { cursor: pointer; border-radius: 3px; }
.frq.tune:hover { background: var(--bnf-sel); }
.ftype { width: 46px; }
.mhz { width: 58px; font-variant-numeric: tabular-nums; }
.fname { flex: 1; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; opacity: .85; }
</style>
