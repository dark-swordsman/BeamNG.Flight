#!/usr/bin/env python3
"""UI tests (development only, #170): click through our UI in the running game and check what it shows, by script.

  python3 dev/uitest.py                  run every test in dev/uitests/
  python3 dev/uitest.py dock mfd         run these (dev/uitests/dock.py, ...)
  python3 dev/uitest.py --list           the tests, with what each checks

Needs the game in a level with our app on screen and the dev mod (dev/remote.py's 'js' command). Run it on the machine
the game runs on. A test is a file with a docstring and `def run(ui)`, using the steps of class UI (most are in dev/review/page.py); the first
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
sys.path.insert(0, os.path.join(HERE, 'review'))
from page import Failed  # noqa: E402
from targets.beamng import Target  # noqa: E402

TESTS = os.path.join(HERE, 'uitests')


class UI(Target):
    """The steps a test can use: those of dev/review/page.py, GE Lua, and waiting for Lua."""

    def lua(self, code):
        """GE Lua, an expression or statements; its result"""
        return self.call(code)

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
