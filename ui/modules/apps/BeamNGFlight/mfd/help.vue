<!-- MFD page HELP: the player guide inside the unit. It opens on a quick reference (the default keys, one line per
     page and per autopilot mode, the first-time setup), as real units carry one, written by hand here; the other
     chapters are the whole player guide, docs/guide/, converted by tools/guide.py into guide.js (#75: the game can't
     open the guide on GitHub, docs/QUIRKS.md).
     The menu button (three bars) at the top left opens the menu: the chapters, and under the one shown its sections;
     a click goes there. When the page is wide enough (SETTINGS.helpMenuDockEm) the menu is a column beside the text
     and stays open until the button closes it; narrower, it opens over the text and closes after a click. ‹ › step through the chapters. Links between chapters jump in place; links
     out of the guide (GitHub, BeamNG.Earth) show their address on hover, since the game won't open them. The wheel
     scrolls the text or the menu, whichever is under the pointer (mfd.vue, data-scroll). The place (chapter, menu,
     how far each chapter is scrolled) is kept across page switches (HELP in common.js).
     Keep the quick reference in step with docs/guide/ when either changes.
     LATER: the keys as the player has bound them, not our defaults (#52). -->
<template>
  <div class="help">
    <div class="head">
      <span class="burger" :class="{ on: HELP.menu }" title="chapters" @click="HELP.menu = !HELP.menu"><i></i><i></i><i></i></span>
      <b class="title">{{ current.title }}</b>
      <span class="step" :class="{ off: at <= 0 }" title="previous chapter" @click="step(-1)">‹</span>
      <span class="step" :class="{ off: at >= CHAPTERS.length - 1 }" title="next chapter" @click="step(1)">›</span>
    </div>
    <div ref="main" class="main" :class="{ docked }">
      <div ref="text" class="text" :class="{ under: HELP.menu && !docked, beside: HELP.menu && docked }" data-scroll @scroll="saveTop" @click="click">
        <div v-if="HELP.chapter === 'quick'" class="quick">
          <section>
            <h3>FIRST TIME</h3>
            <p><b>Getting started:</b> <a class="open" @click.stop="WELCOME.open = true">the welcome panel</a>: the basics. The plane
              icon left of the autopilot has the <b>SETTINGS</b>: the instruments' places, the screen layouts.</p>
            <p><b>Radar altimeter:</b> parked on level ground, SYS → ZERO RA. Once per plane model; until then RA reads amber.</p>
            <p><b>Plane without a profile:</b> the instruments work; the autopilot flies HDG and NAV at most
              (<a class="go" data-go="planes#what-a-plane-without-a-profile-gets">Planes</a>).</p>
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
              bug report: SYS → STATUS. More in <a class="go" data-go="troubleshooting">Troubleshooting</a>.</p>
          </section>
          <p class="dim">The full guide: the menu button at the top left, or ›.</p>
        </div>
        <div v-else class="md" v-html="current.html"></div>
      </div>
      <div v-if="HELP.menu" class="menu" data-scroll>
        <template v-for="c in CHAPTERS" :key="c.id">
          <div class="item" :class="{ on: c.id === HELP.chapter }" @click="go(c.id)">{{ c.title }}</div>
          <template v-if="c.id === HELP.chapter">
            <div v-for="s in c.sections || []" :key="s.id" class="item sub" :class="'l' + s.level" @click="go(c.id + '#' + s.id)">{{ s.title }}</div>
          </template>
        </template>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onBeforeUnmount, nextTick } from "vue"
import { HELP, SETTINGS, WELCOME, showMod } from "../shared/common.js"
import { GUIDE } from "./guide.js"

const CHAPTERS = [{ id: "quick", title: "Quick reference" }].concat(GUIDE)
const at = computed(() => Math.max(0, CHAPTERS.findIndex(c => c.id === HELP.chapter)))
const current = computed(() => CHAPTERS[at.value])

const text = ref(null)
function saveTop() { if (text.value) HELP.top[HELP.chapter] = text.value.scrollTop }

// go to "chapter" or "chapter#anchor" (guide.js's data-go, the menu): the anchor's element ids are g-<chapter>-<anchor>
// (tools/guide.py); a chapter alone opens where it was last left
function go(target) {
  const [cid, anchor] = target.split("#")
  if (!CHAPTERS.some(c => c.id === cid)) return
  HELP.chapter = cid
  if (!docked.value) HELP.menu = false
  nextTick(() => {
    const el = text.value
    if (!el) return
    const a = anchor && el.querySelector("#g-" + cid + "-" + anchor)
    el.scrollTop = a ? a.offsetTop - 4 : (anchor ? 0 : HELP.top[cid] || 0)
    saveTop()
  })
}
function step(d) {
  const c = CHAPTERS[at.value + d]
  if (c) { go(c.id); nextTick(() => { if (text.value) text.value.scrollTop = 0; saveTop() }) }
}
// links in the text: one between chapters jumps; a plane mod's (a.mod, #89) opens its page in the game's mod
// repository; any other out of the guide does nothing (its title shows the address)
function click(e) {
  const a = e.target && e.target.closest && e.target.closest("a.go, a.mod")
  if (!a) return
  if (a.classList.contains("mod")) showMod(a.dataset.mod)
  else go(a.dataset.go)
}
// wide enough for the menu beside the text: the page's width in em of its own font, kept current as the MFD is resized
const main = ref(null), docked = ref(false)
let ro = null
function measure() {
  const el = main.value
  if (el) docked.value = el.clientWidth / (parseFloat(getComputedStyle(el).fontSize) || 12) >= SETTINGS.helpMenuDockEm
}
onMounted(() => {
  if (text.value) text.value.scrollTop = HELP.top[HELP.chapter] || 0
  measure()
  ro = new ResizeObserver(measure)
  if (main.value) ro.observe(main.value)
})
onBeforeUnmount(() => { if (ro) ro.disconnect() })

// the default bindings (settings/inputmaps/keyboard_beamngFlight.json)
const KEYS = [
  ["Alt+0", "hide / show the instruments"],
  ["Alt+9", "edit the layout (also: the plane icon, its SETTINGS)"],
  ["Alt+1", "autopilot on / off"],
  ["Alt+2 3 4 5", "HDG, ALT, VS, FLC"],
  ["Alt+H / J", "heading bug −5° / +5°"],
  ["Alt+PgDn / PgUp", "altitude bug −100 / +100 ft"],
  ["Alt+End / Home", "VS bug −100 / +100 fpm"],
]
const PAGES = [
  ["MAP", "moving map; click to pick a point, then DTO / +FPL / INS"],
  ["FPL", "the flight plan: type an ident or lat lon to add"],
  ["PLANS", "saved plans: SAVE, LOAD, INV (the way back); Little Navmap plans too"],
  ["NRST", "nearest airports; double-click: direct-to"],
  ["DTO", "direct-to: type a code; HDG sets the heading bug"],
  ["INFO", "an airport's details, runways and frequencies"],
  ["RADIO", "COM 1: active and standby frequency, swap, volume; talk with others"],
  ["UTIL", "timers: generic, flight, departure"],
  ["SYS", "settings, radar altimeter zero, joining a server, versions"],
  ["HELP", "this quick reference and the full guide"],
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
.help { height: 100%; display: flex; flex-direction: column; font-size: 12px; line-height: 1.45; }
.head { display: flex; align-items: center; gap: 8px; padding-bottom: 4px; margin-bottom: 4px; border-bottom: 1px solid var(--bnf-line); }
.title { flex: 1; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; letter-spacing: .04em; }
/* the menu button: three bars drawn in CSS (a ☰ glyph may be missing from the game's fonts) */
.burger { cursor: pointer; display: flex; flex-direction: column; justify-content: center; gap: 3px; width: 22px; height: 18px;
  padding: 0 4px; border-radius: 3px; background: var(--bnf-btn); border: 1px solid var(--bnf-line); }
.burger i { display: block; height: 2px; background: var(--bnf-text); border-radius: 1px; }
.burger.on, .burger:hover { background: var(--bnf-sel); }
.step { cursor: pointer; user-select: none; padding: 0 7px; font-size: 16px; font-weight: bold; line-height: 1.1; border-radius: 3px; }
.step:hover { background: var(--bnf-sel); }
.step.off { opacity: .3; cursor: default; background: none; }
.main { flex: 1; min-height: 0; position: relative; }
/* positioned, so an anchor's offsetTop counts from here (go()) */
.text { position: absolute; inset: 0; overflow: hidden; padding-right: 4px; }
.text.under { opacity: .25; }
.menu { position: absolute; top: 0; left: 0; bottom: 0; width: min(65%, 17em); overflow: hidden; padding: 2px 0;
  /* the panel colour twice over: it's see-through, and the text under the menu showed through */
  background: linear-gradient(var(--bnf-panel), var(--bnf-panel)), var(--bnf-panel);
  border: 1px solid var(--bnf-line); border-radius: 3px; box-shadow: 0 2px 10px rgba(0, 0, 0, .5); }
/* docked: the menu is a column on the left, the text beside it */
.docked .menu { width: 14em; background: none; box-shadow: none; border-width: 0 1px 0 0; border-radius: 0; }
.text.beside { left: calc(14em + 8px); }
.item { cursor: pointer; padding: 3px 8px; font-weight: bold; }
.item:hover { background: var(--bnf-sel); }
.item.on { box-shadow: inset 3px 0 0 var(--bnf-bug); }
.item.sub { font-weight: normal; color: var(--bnf-dim); padding-left: 18px; }
.item.sub.l3 { padding-left: 28px; }
.item.sub:hover { color: var(--bnf-text); }

section { margin-bottom: 10px; }
h3 { margin: 0 0 4px; font-size: 13px; letter-spacing: .06em; }
p { margin: 3px 0; }
.row { display: flex; gap: 8px; }
.key { flex: 0 0 9em; }
.dim { color: var(--bnf-dim); }

/* links: between chapters (jump), and out of the guide (the address on hover; the game won't open it) */
.text :deep(a.go), .text :deep(a.mod), a.open { color: var(--bnf-bug); cursor: pointer; text-decoration: underline; }
.text :deep(a.ext) { text-decoration: underline dotted; cursor: help; }
/* the converted guide (guide.js): ## is h4, ### is h5 */
.md :deep(h4) { margin: 12px 0 4px; font-size: 13px; letter-spacing: .04em; color: var(--bnf-bug); }
.md :deep(h4:first-child) { margin-top: 0; }
.md :deep(h5) { margin: 10px 0 3px; font-size: 12px; }
.md :deep(p) { margin: 4px 0; }
.md :deep(ul), .md :deep(ol) { margin: 3px 0; padding-left: 1.4em; }
.md :deep(li) { margin: 2px 0; }
.md :deep(code) { padding: 0 3px; border-radius: 2px; background: var(--bnf-btn); font-size: 11px; overflow-wrap: anywhere; }
.md :deep(table) { width: 100%; margin: 4px 0; border-collapse: collapse; font-size: 11px; }
.md :deep(th), .md :deep(td) { padding: 2px 4px; border: 1px solid var(--bnf-line); text-align: left; vertical-align: top; }
.md :deep(th) { background: var(--bnf-btn); }
.md :deep(.yes) { color: var(--bnf-on-line); }
.md :deep(.no) { color: var(--bnf-warn); }
</style>
