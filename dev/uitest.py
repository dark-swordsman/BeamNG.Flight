#!/usr/bin/env python3
"""UI tests (development only, #170): click through our UI in the running game and check what it shows, by script.

  python3 dev/uitest.py                  run every test in dev/uitests/
  python3 dev/uitest.py dock mfd         run these (dev/uitests/dock.py, ...)
  python3 dev/uitest.py --list           the tests, with what each checks

Needs the game in a level with our app on screen and the dev mod (dev/remote.py's 'js' command). Run it on the machine
the game runs on. A test is a file with a docstring and `def run(ui)`, using the steps of class UI below; the first
step that fails ends that test. Prints a line per step and PASS / FAIL per test; exits 1 if any failed.

An element is named by a CSS selector and, optionally, its text: ui.click('.bnf-btn', 'EDIT LAYOUT'). Text matches the
element's whole text, ignoring case and spacing; '~text' matches a part of it.

A click counts only where a real mouse would land: the element must be on screen, and the topmost element at its centre
must be it (or inside it). If another UI app covers it the step fails and names that app. The events themselves are
made by script, so this doesn't test the game's own mouse handling, nor how anything looks.
"""
import importlib.util
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import remote  # noqa: E402

TESTS = os.path.join(HERE, 'uitests')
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
  const host = top && top.closest(".ui-app-host"), mine = el.closest(".ui-app-host")
  if (host && host !== mine) return "covered by the UI app " + (host.dataset.appName || "?")
  return "covered by " + (top ? "<" + top.tagName.toLowerCase() + " class='" + top.className + "'>" : "nothing clickable")
}
const until = async (fn, s) => { const end = performance.now() + s * 1000
  for (;;) { const v = fn(); if (v) return v; if (performance.now() > end) return null
    await new Promise(r => setTimeout(r, 50)) } }
"""


class Failed(Exception):
    pass


class UI:
    """The steps a test can use. Each raises Failed, with why, when it can't be done."""

    def __init__(self, verbose=True):
        self.verbose = verbose

    # ---- the ways in ----
    def js(self, body):
        """run the body of an async function in the page (HELPERS at hand); its return value"""
        ok, v = remote.send('js', HELPERS + body)
        if not ok:
            raise Failed(str(v))
        return v

    def lua(self, code):
        """GE Lua, an expression or statements; its result"""
        ok, v = remote.send('lua', code)
        if not ok:
            raise Failed('lua: %s' % v)
        return v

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

    def wait_lua(self, what, code, wait=30):
        """wait until a GE Lua expression is true"""
        end = time.time() + wait
        while time.time() < end:
            if self.lua(code) is True:
                return self._say('ok ' + what)
            time.sleep(0.25)
        raise Failed('%s: not within %d s' % (what, wait))


def load(name):
    path = os.path.join(TESTS, name + '.py')
    if not os.path.exists(path):
        sys.exit('no test %s (dev/uitests/%s.py)' % (name, name))
    spec = importlib.util.spec_from_file_location('uitest_' + name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    names = [a for a in sys.argv[1:] if not a.startswith('-')]
    if any(a.startswith('-') and a != '--list' for a in sys.argv[1:]):
        sys.exit(__doc__)
    names = names or sorted(f[:-3] for f in os.listdir(TESTS) if f.endswith('.py'))
    if '--list' in sys.argv:
        for n in names:
            print('%-16s %s' % (n, (load(n).__doc__ or '').strip().split('\n')[0]))
        return
    failed = []
    for n in names:
        print(n)
        try:
            load(n).run(UI())
            print('  PASS ' + n)
        except (Failed, OSError) as e:
            failed.append(n)
            print('  FAIL %s: %s' % (n, e))
    print('%d of %d passed%s' % (len(names) - len(failed), len(names), ': failed ' + ', '.join(failed) if failed else ''))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
