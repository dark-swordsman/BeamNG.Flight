// The guided review's side in the page (review.py puts CONFIG before this and runs it): window.__review, with the card,
// the ring round what changed, the pointer, and the tap on the page's event hub for made-up states.
// CONFIG: hub (JS for an object whose emit(name, payload) every message to the page passes, or null), events (name
// prefixes it may touch), keyboard (JS on => ..., called when a note is typed), panels (selector of what the card
// should not hide), giveUpS (no word from review.py for this long: clean up).
if (window.__review) window.__review.end()
const bus = CONFIG.hub ? (0, eval)(CONFIG.hub) : null
if (CONFIG.hub && !(bus && typeof bus.emit === "function")) throw new Error("no event hub at " + CONFIG.hub)
const own = bus && Object.prototype.hasOwnProperty.call(bus, "emit"), emit = bus && bus.emit
const patches = {}, last = {}
const merge = (a, b) => {
  if (!b || typeof b !== "object" || Array.isArray(b)) return b
  const o = Object.assign({}, a && typeof a === "object" ? a : {})
  for (const k in b) o[k] = merge(o[k], b[k])
  return o
}
if (bus) bus.emit = function (name, ...args) {
  if (CONFIG.events.some(p => String(name).startsWith(p))) {
    last[name] = args[0]
    if (patches[name] && args[0]) args[0] = merge(args[0], patches[name])
  }
  return emit.call(this, name, ...args)
}
const style = document.createElement("style")
style.textContent = `
.rvw { position: fixed; z-index: 2147483000; box-sizing: border-box; font: 14px/1.4 sans-serif; }
.rvw-ring { border: 3px solid #ff4fd8; border-radius: 6px; box-shadow: 0 0 14px #ff4fd8; pointer-events: none; display: none; }
.rvw-dot { width: 22px; height: 22px; margin: -11px 0 0 -11px; border-radius: 50%; background: rgba(255,79,216,.55);
  border: 2px solid #fff; pointer-events: none; display: none; transition: left .45s, top .45s, transform .12s; }
.rvw-card { width: 420px; max-width: 40vw; padding: 12px 14px; background: #17131c; color: #f2eef6; border: 2px solid #ff4fd8;
  border-radius: 8px; pointer-events: auto; }
.rvw-card.busy { pointer-events: none; opacity: .75; }
.rvw-card .top { display: flex; justify-content: space-between; font-size: 12px; color: #c9b8d6; }
.rvw-card h4 { margin: 4px 0 8px; font-size: 17px; color: #fff; }
.rvw-card p { margin: 0 0 7px; } .rvw-card p b { color: #ff9be9; }
.rvw-card .bad { color: #ffb300; }
.rvw-card input { width: 100%; box-sizing: border-box; margin: 2px 0 8px; padding: 5px 7px; background: #2a2333; color: #fff;
  border: 1px solid #6d5a7d; border-radius: 4px; font: inherit; }
.rvw-card .keys { display: flex; flex-wrap: wrap; gap: 6px; }
.rvw-card .key { cursor: pointer; padding: 4px 9px; border-radius: 4px; background: #3a3146; font-weight: bold; font-size: 12px; }
.rvw-card .key.on { background: #a1257f; } .rvw-card .values { align-items: center; margin-bottom: 8px; }
.rvw-card .key:hover { background: #57486a; } .rvw-card .key.good { background: #2e7d32; } .rvw-card .key.change { background: #a85f00; }`
document.head.appendChild(style)
const div = cls => { const e = document.createElement("div"); e.className = "rvw " + cls; document.body.appendChild(e); return e }
const ring = div("rvw-ring"), card = div("rvw-card"), dot = div("rvw-dot")
const keyboard = (0, eval)(CONFIG.keyboard)   // (on: a note is being typed)
let at = null, answer = null, beat = performance.now(), typing = false
const type = on => { if (on !== typing) { typing = on; keyboard(on) } }
const target = () => at && [...document.querySelectorAll(at)].find(e => e.getBoundingClientRect().width > 0)
const add = (parent, tag, text, cls) => { const e = document.createElement(tag); if (text) e.textContent = text; if (cls) e.className = cls; parent.appendChild(e); return e }
const overlap = (a, b) => Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left)) * Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top))
// the card goes where it hides least: what changed counts most, then the page's other panels
const place = () => {
  const w = card.offsetWidth, h = card.offsetHeight, m = 16, t = target()
  const boxes = [...(CONFIG.panels ? document.querySelectorAll(CONFIG.panels) : [])].map(e => e.getBoundingClientRect())
  let best = null
  for (const x of [m, (innerWidth - w) / 2, innerWidth - w - m]) for (const y of [m, (innerHeight - h) / 2, innerHeight - h - m]) {
    const r = { left: x, top: y, right: x + w, bottom: y + h }
    const cost = (t ? 20 * overlap(r, t.getBoundingClientRect()) : 0) + boxes.reduce((s, b) => s + overlap(r, b), 0)
    if (!best || cost < best.cost) best = { cost, x, y }
  }
  card.style.left = best.x + "px"; card.style.top = best.y + "px"
}
const timer = setInterval(() => {
  if (performance.now() - beat > CONFIG.giveUpS * 1000) return R.end()
  const t = target()
  ring.style.display = t ? "block" : "none"
  if (t) { const r = t.getBoundingClientRect()
    Object.assign(ring.style, { left: r.x - 6 + "px", top: r.y - 6 + "px", width: r.width + 12 + "px", height: r.height + 12 + "px" }) }
}, 100)
const R = window.__review = {
  beat() { beat = performance.now() },
  take() { const a = answer; answer = null; return a },
  patch(name, p) {
    if (!bus) throw new Error("this target has no event hub to force")
    if (p) patches[name] = p; else delete patches[name]
    if (last[name]) bus.emit(name, last[name])
  },
  async point(x, y) {
    dot.style.display = "block"; dot.style.left = x + "px"; dot.style.top = y + "px"
    await new Promise(r => setTimeout(r, 480))
    dot.style.transform = "scale(.6)"; setTimeout(() => { dot.style.transform = "" }, 150)
  },
  show(s) {
    type(false); R.beat(); answer = null
    at = s.busy ? null : s.at
    if (!s.busy) dot.style.display = "none"
    card.textContent = ""; card.classList.toggle("busy", !!s.busy)
    const top = add(card, "div", null, "top")
    add(top, "span", s.count + (s.ref ? " · " + s.ref : "")); add(top, "span", s.busy ? "showing…" : "")
    add(card, "h4", s.title)
    for (const [label, key] of [["Before: ", "before"], ["Now: ", "now"], ["Look at: ", "look"], ["Made up for this step: ", "fake"]])
      if (s[key]) { const p = add(card, "p"); add(p, "b", label); p.append(s[key]) }
    if (s.error) add(card, "p", "Couldn't show it: " + s.error, "bad")
    if (!s.busy) {
      if (s.values) {
        const row = add(card, "div", null, "keys values"); add(row, "span", "Show with:")
        s.values.forEach((name, i) => add(row, "span", name, "key" + (i === s.value ? " on" : ""))
          .addEventListener("click", () => { answer = { action: "value", value: i, note: note.value.trim() } }))
      }
      const note = add(card, "input"); note.placeholder = "a note (what to change, or anything)"; note.maxLength = 500; note.value = s.note || ""
      note.addEventListener("focus", () => type(true)); note.addEventListener("blur", () => type(false))
      for (const ev of ["keydown", "keyup", "keypress"]) note.addEventListener(ev, e => e.stopPropagation())
      const keys = add(card, "div", null, "keys")
      for (const [text, action, cls] of [["LOOKS GOOD", "good", "good"], ["CHANGE IT", "change", "change"], ["SKIP", "skip"], ["BACK", "back"], ["AGAIN", "again"], ["✕ STOP", "stop"]])
        add(keys, "span", text, "key " + (cls || "")).addEventListener("click", () => { answer = { action, note: note.value.trim() } })
    }
    place()
  },
  end() {
    clearInterval(timer); type(false)
    for (const n of Object.keys(patches)) R.patch(n, null)
    if (own) bus.emit = emit; else if (bus) delete bus.emit
    for (const e of [style, ring, card, dot]) e.remove()
    delete window.__review
  },
}
