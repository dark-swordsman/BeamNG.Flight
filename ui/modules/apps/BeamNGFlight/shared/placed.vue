<!-- One placed part of the full-screen app (#9): puts its content where the layout says (shared/layout.js) and, in edit
     mode, lets the player move it (drag anywhere on it) and resize it (drag a corner; the opposite corner stays put,
     the shape is kept). Dragged edges snap to the screen's edges and centre lines and to the other parts' edges, with
     guide lines while they do; Shift places freely. The new place is saved when the drag ends.
     Two kinds of content:
       aspect   (the PFD, MFD) the content fills the box, which keeps this width : height
       natural  (the autopilot) the content is laid out this many px wide and scaled as a whole to the box's width;
                its height follows the content's (an extra line under the AP panel makes the box taller)
     A folded part (item.fold: the MFD folded to its top bars by its own button) keeps its width and takes its
     content's height instead of the shape's.
     A minimized part (its tab on the dock) isn't drawn, except faintly in edit mode so it can still be placed.
     A part under another app's click-taking frame (layout.js findBlockers) says so on its label in edit mode: that
     app gets the clicks there once edit mode ends. -->
<template>
  <div v-if="!item.min || LAYOUT.editing" class="bnf-placed" :class="{ editing: LAYOUT.editing, minimized: item.min }" :style="boxStyle">
    <div v-if="natural" ref="inner" class="inner" :style="innerStyle"><slot /></div>
    <div v-else ref="fill" class="fill" :class="{ folded: item.fold }"><slot /></div>
    <div v-if="LAYOUT.editing" class="edit" @pointerdown="start($event, 'move')">
      <span v-if="label || under.length" class="label" :class="{ warn: under.length }">{{ label }}{{ item.min ? " (minimized)" : "" }}{{
        under.length ? (label ? " · " : "") + "under " + under.join(", ") + ": no clicks there" : "" }}</span>
      <span v-for="c in CORNERS" :key="c" class="handle" :class="c" @pointerdown.stop="start($event, c)" />
    </div>
  </div>
</template>

<script setup>
import { ref, computed, watchEffect, onMounted, onBeforeUnmount } from "vue"
import { LAYOUT, RECTS, rectOf, fromRect, saveLayout, snapTargets, snap } from "./layout.js"

const props = defineProps({
  id: { type: String, required: true },
  label: { type: String, default: "" },
  aspect: { type: Number, default: 0 },    // width / height, for content that fills the box
  natural: { type: Number, default: 0 },   // px, for content scaled as a whole
  minVh: { type: Number, default: 10 },    // smallest width, vh
})

const item = computed(() => LAYOUT.items[props.id])
const CORNERS = ["tl", "tr", "bl", "br"]

// the natural content's own height (px, unscaled), or a folded part's content height, followed as it changes
const inner = ref(null)
const fill = ref(null)
const innerH = ref(100)
const foldH = ref(40)
let ro = null
onMounted(() => {
  ro = new ResizeObserver(() => {
    if (inner.value) innerH.value = inner.value.offsetHeight
    if (fill.value && fill.value.firstElementChild) foldH.value = fill.value.firstElementChild.offsetHeight
  })
  if (inner.value) { ro.observe(inner.value); innerH.value = inner.value.offsetHeight }
  if (fill.value && fill.value.firstElementChild) ro.observe(fill.value.firstElementChild)
})
onBeforeUnmount(() => { if (ro) ro.disconnect(); delete RECTS[props.id] })

// height (px) for a width (px)
const hOf = w => props.natural ? innerH.value * w / props.natural : item.value.fold ? foldH.value : w / props.aspect
const rect = computed(() => rectOf(props.id, hOf))
watchEffect(() => { RECTS[props.id] = rect.value })

// the other apps (LAYOUT.blockers) whose click-taking frame overlaps this part: their names
const under = computed(() => {
  const r = rect.value
  return LAYOUT.blockers.filter(b => b.x < r.x + r.w && r.x < b.x + b.w && b.y < r.y + r.h && r.y < b.y + b.h).map(b => b.name)
})

const boxStyle = computed(() => {
  const r = rect.value
  return { left: r.x + "px", top: r.y + "px", width: r.w + "px", height: item.value.fold ? "auto" : r.h + "px" }
})
const innerStyle = computed(() => ({
  width: props.natural + "px", transform: "scale(" + rect.value.w / props.natural + ")",
}))

// Dragging: what moves (`move`, or the corner held), where the pointer and the box started
let drag = null
function start(e, what) {
  if (e.button !== 0) return
  e.preventDefault()
  e.currentTarget.setPointerCapture(e.pointerId)
  drag = { what, px: e.clientX, py: e.clientY, r: { ...rect.value }, el: e.currentTarget }
  drag.el.addEventListener("pointermove", move)
  drag.el.addEventListener("pointerup", end)
  drag.el.addEventListener("pointercancel", end)
}
function move(e) {
  if (!drag) return
  const dx = e.clientX - drag.px, dy = e.clientY - drag.py, r0 = drag.r
  const W = LAYOUT.screen.w, H = LAYOUT.screen.h, free = e.shiftKey
  const guides = []
  let r
  if (drag.what === "move") {
    r = { ...r0, x: r0.x + dx, y: r0.y + dy }
    if (!free) {
      const sx = snap([r.x, r.x + r.w / 2, r.x + r.w], snapTargets(props.id, "x"))
      const sy = snap([r.y, r.y + r.h / 2, r.y + r.h], snapTargets(props.id, "y"))
      r.x += sx.d; r.y += sy.d
      if (sx.at !== null) guides.push({ x: sx.at })
      if (sy.at !== null) guides.push({ y: sy.at })
    }
    r.x = Math.max(0, Math.min(W - r.w, r.x)); r.y = Math.max(0, Math.min(H - r.h, r.y))
  } else {
    // the corner follows the pointer; the box keeps its shape, so the width comes from whichever way the pointer
    // went further; the opposite corner stays put. A folded part sizes by its width alone (its height is its bars'),
    // still kept to where its full shape would fit.
    const left = drag.what[1] === "l", top = drag.what[0] === "t"
    const folded = !!(props.aspect && item.value.fold)
    const ratio = props.aspect || r0.w / r0.h
    let w = r0.w + (left ? -dx : dx)
    if (!folded) w = Math.max(w, (r0.h + (top ? -dy : dy)) * ratio)
    if (!free) {   // snap the moving side edge
      const edge = left ? r0.x + r0.w - w : r0.x + w
      const s = snap([edge], snapTargets(props.id, "x"))
      if (s.at !== null) { w += left ? -s.d : s.d; guides.push({ x: s.at }) }
    }
    const vh = H / 100
    const maxW = Math.min(left ? r0.x + r0.w : W - r0.x, (top ? r0.y + r0.h : H - r0.y) * ratio)
    w = Math.max(props.minVh * vh, Math.min(maxW, w))
    const h = folded ? r0.h : w / ratio
    r = { x: left ? r0.x + r0.w - w : r0.x, y: top ? r0.y + r0.h - h : r0.y, w, h }
  }
  LAYOUT.guides = guides
  fromRect(props.id, r, !!props.natural)
}
function end() {
  if (!drag) return
  drag.el.removeEventListener("pointermove", move)
  drag.el.removeEventListener("pointerup", end)
  drag.el.removeEventListener("pointercancel", end)
  drag = null
  LAYOUT.guides = []
  saveLayout()
}
</script>

<style scoped>
.bnf-placed { position: absolute; }
.fill { width: 100%; height: 100%; }
.fill > :deep(*) { width: 100%; height: 100%; }
.fill.folded { height: auto; }
.fill.folded > :deep(*) { height: auto; }
.inner { transform-origin: 0 0; }
.inner > :deep(*) { width: 100%; }
.minimized { opacity: .35; }
.edit {
  position: absolute; inset: 0; pointer-events: auto; cursor: move; z-index: 10;
  outline: 2px dashed var(--bnf-bug); outline-offset: 2px; background: var(--bnf-bug-bg);
}
.label {
  position: absolute; left: 4px; top: 4px; padding: 1px 6px; border-radius: 3px; font: bold 12px sans-serif;
  background: var(--bnf-panel); color: var(--bnf-bug); white-space: nowrap;
}
.label.warn { color: var(--bnf-warn); white-space: normal; max-width: 90%; z-index: 1; }
.handle { position: absolute; width: 14px; height: 14px; background: var(--bnf-bug); border-radius: 2px; }
.handle.tl { left: -7px; top: -7px; cursor: nwse-resize; }
.handle.br { right: -7px; bottom: -7px; cursor: nwse-resize; }
.handle.tr { right: -7px; top: -7px; cursor: nesw-resize; }
.handle.bl { left: -7px; bottom: -7px; cursor: nesw-resize; }
</style>
