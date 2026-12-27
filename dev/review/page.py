"""Steps on a page: find, click, fill, wheel, look. Knows nothing about any project: a target (targets/*.py) says how
to run JavaScript in its page. Used by the guided review (review.py) and by UI tests (dev/uitest.py)."""
import json

WAIT_S = 5     # how long a step waits for its element

# In the page, before each step: find(sel, text) -> the visible matches; hit(el) -> null when a mouse at its centre
# reaches it, else what is in the way; until(fn, s) -> fn's first truthy result, or null after s seconds.
HELPERS = r"""
const norm = t => (t || "").replace(/\s+/g, " ").trim().toLowerCase()
const shown = el => { const r = el.getBoundingClientRect(), c = getComputedStyle(el)
  return r.width > 0 && r.height > 0 && c.visibility !== "hidden" }
const find = (sel, text) => [...document.querySelectorAll(sel)].filter(el => {
  if (!shown(el)) return false
  if (text === null) return true
  const t = norm(el.textContent)
  return text[0] === "~" ? t.includes(norm(text.slice(1))) : t === norm(text) })
const centre = el => { const r = el.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] }
const hit = el => {
  const [x, y] = centre(el)
  if (x < 0 || y < 0 || x >= innerWidth || y >= innerHeight) return "it is off the screen"
  const top = document.elementFromPoint(x, y)
  if (top && el.contains(top)) return null
  const who = top && owner(top, el)
  if (who) return "covered by " + who
  return "covered by " + (top ? "<" + top.tagName.toLowerCase() + " class='" + top.className + "'>" : "nothing clickable")
}
const until = async (fn, s) => { const end = performance.now() + s * 1000
  for (;;) { const v = fn(); if (v) return v; if (performance.now() > end) return null
    await new Promise(r => setTimeout(r, 50)) } }
"""


class Failed(Exception):
    """a step couldn't be done; the text says why"""


class Page:
    """The steps. Each raises Failed, with why, when it can't be done. A target subclasses it."""

    OWNER = '() => null'   # JS (top, el) => a name for what covers el (top is the topmost element there), or null

    def __init__(self, verbose=True):
        self.verbose = verbose

    # ---- what a target supplies ----
    def raw_js(self, code):
        """run the body of an async function in the page; its return value (JSON). Raises Failed on an error in it,
        OSError when the page can't be reached"""
        raise NotImplementedError

    def call(self, code):
        """code in the program behind the page, if the target has a way in; its result"""
        raise Failed('this target has no way to call the program')

    def literal(self, value):
        """a value as the program's own source text, to put inside call()'s code"""
        return json.dumps(value)

    # ---- the steps ----
    def js(self, body):
        """raw_js with HELPERS at hand"""
        return self.raw_js('const owner = %s\n%s%s' % (self.OWNER, HELPERS, body))

    def _say(self, text):
        if self.verbose:
            print('    ' + text)

    @staticmethod
    def _name(sel, text):
        return sel + (' "%s"' % text if text else '')

    def _on(self, sel, text, nth, act):
        """wait for the element and until a mouse reaches it, then run act (JS; `el`, `x`, `y`)"""
        r = self.js("""
          const args = %s
          let why = "not on screen"
          const el = await until(() => {
            const els = find(args.sel, args.text)
            const e = els[args.nth]
            if (!e) { why = els.length ? "only " + els.length + " found" : "not on screen"; return null }
            why = hit(e)
            if (why && why === "it is off the screen" || why && e.closest("[data-scroll]")) e.scrollIntoView({ block: "nearest" })
            return why ? null : e
          }, args.wait)
          if (!el) return { why }
          if (window.__review) await window.__review.point(...centre(el))   // (a guided review: review.py)
          const [x, y] = centre(el)
          %s
          return {}""" % (json.dumps({'sel': sel, 'text': text, 'nth': nth, 'wait': WAIT_S}), act))
        if r and r.get('why'):
            raise Failed('%s: %s' % (self._name(sel, text), r['why']))

    # ---- steps ----
    def click(self, sel, text=None, nth=0):
        self._on(sel, text, nth, """
          const at = document.elementFromPoint(x, y)
          for (const [T, type] of [[PointerEvent, "pointerdown"], [MouseEvent, "mousedown"], [PointerEvent, "pointerup"],
                                   [MouseEvent, "mouseup"], [MouseEvent, "click"]])
            at.dispatchEvent(new T(type, { bubbles: true, cancelable: true, view: window, clientX: x, clientY: y,
              button: 0, pointerId: 1, isPrimary: true }))""")
        self._say('click ' + self._name(sel, text))

    def wheel(self, sel, notches, text=None, nth=0):
        """turn the mouse wheel over it: notches down (positive) or up"""
        self._on(sel, text, nth, """
          const n = %d
          for (let i = 0; i < Math.abs(n); i++)
            el.dispatchEvent(new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: Math.sign(n) * 120, clientX: x, clientY: y }))"""
                 % notches)
        self._say('wheel %+d on %s' % (notches, self._name(sel, text)))

    def fill(self, sel, value):
        """put this text in an input"""
        self._on(sel, None, 0, 'el.value = %s; el.dispatchEvent(new Event("input", { bubbles: true }))' % json.dumps(value))
        self._say('fill %s with %s' % (sel, value))

    def reachable(self, sel, text=None, nth=0):
        """a mouse could click it (nothing is clicked)"""
        self._on(sel, text, nth, '')
        self._say('reachable ' + self._name(sel, text))

    def see(self, sel, text=None, wait=WAIT_S):
        """it's shown (or shows within wait seconds)"""
        if not self.js('return !!(await until(() => find(%s, %s).length, %s))' % (json.dumps(sel), json.dumps(text), wait)):
            raise Failed('%s: not shown' % self._name(sel, text))
        self._say('see ' + self._name(sel, text))

    def gone(self, sel, text=None, wait=WAIT_S):
        """it isn't shown (or goes within wait seconds)"""
        if not self.js('return !!(await until(() => !find(%s, %s).length, %s))' % (json.dumps(sel), json.dumps(text), wait)):
            raise Failed('%s: still shown' % self._name(sel, text))
        self._say('gone ' + self._name(sel, text))

    def text(self, sel, nth=0):
        """the element's text (None when it isn't shown)"""
        return self.js('const e = find(%s, null)[%d]; return e ? e.textContent.replace(/\\s+/g, " ").trim() : null'
                       % (json.dumps(sel), nth))

    def check(self, what, ok, got=None):
        """any other condition, with its name"""
        if not ok:
            raise Failed('%s%s' % (what, '' if got is None else ' (got %r)' % (got,)))
        self._say('ok ' + what)
