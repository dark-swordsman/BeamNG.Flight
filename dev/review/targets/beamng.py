"""Target: the UI page of a running BeamNG.drive, through the dev mod (dev/remote.py's js and lua commands)."""
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
import remote  # noqa: E402
from page import Failed, Page  # noqa: E402

MAX_REQUEST, PART = 7500, 3000   # bytes (with JSON's own), characters


class Target(Page):
    OWNER = '''(top, el) => { const a = top.closest(".ui-app-host"), mine = el.closest(".ui-app-host")
      return a && a !== mine ? "the UI app " + (a.dataset.appName || "?") : null }'''
    CARD = {
        # every Lua event passes its emit (the game's ui-vue/src/embed/boot.js; StreamHooks.js _hookHandler)
        'hub': 'window.vueEventBus',
        'events': ['BeamNGFlight'],
        # keys go to the page, not the game, while typing
        'keyboard': 'on => bngApi.engineLua("setCEFTyping(" + on + ")")',
        'panels': '.bnf-box',
    }
    # events Lua sends only on a change: how to ask for them again
    RESEND = {
        'BeamNGFlightRadio': "beamngFlight_core.radio('get')",
        'BeamNGFlightSettings': "beamngFlight_core.settings('get')",
    }

    def raw_js(self, code):
        # (the dev mod reads at most 8 KB a request, LuaSocket's datagram size: longer code goes over in parts)
        if len(json.dumps(code)) > MAX_REQUEST:
            self.raw_js('window.__parts = []')
            for i in range(0, len(code), PART):
                self.raw_js('window.__parts.push(%s)' % json.dumps(code[i:i + PART]))
            code = ('const code = window.__parts.join(""); delete window.__parts; '
                    'return await (0, eval)("(async () => {" + code + "\\n})()")')
        ok, v = remote.send('js', code)
        if not ok:
            raise Failed(str(v))
        return v

    def call(self, code):
        """GE Lua, an expression or statements"""
        ok, v = remote.send('lua', code)
        if not ok:
            raise Failed('lua: %s' % v)
        return v

    def literal(self, value):
        return 'nil' if value is None else json.dumps(value, ensure_ascii=False)
