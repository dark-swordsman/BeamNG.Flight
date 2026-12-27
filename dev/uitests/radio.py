"""RADIO: typing, dialling and swapping COM 1's frequencies, volume and squelch; INFO puts a frequency in standby.

Puts back the frequencies, volume and squelch it found."""
import json

# (what Lua saved after each change: asking radio.lua for its message would take it from the UI)
COM = "jsonReadFile('/settings/beamngFlight/radio.json').com[1]"


def com(ui):
    ui.lua("beamngFlight_core.radio('volume', (jsonReadFile('/settings/beamngFlight/radio.json') or { com = { { volume = 0.8 } } }).com[1].volume)")   # (saved at least once)
    return ui.lua('return ' + COM)


def run(ui):
    was = com(ui)
    try:
        ui.click('.bnf-mfd .tab', 'RADIO')
        ui.see('.radio .com')
        ui.js('const e = document.querySelector(".radio .entry"); e.value = "124.65"; '
              'e.dispatchEvent(new Event("input", { bubbles: true })); return true')
        ui.click('.radio .set')
        ui.see('.radio .standby b', '124.650')
        ui.wheel('.radio .big', -1)
        ui.see('.radio .standby b', '125.650')
        ui.wheel('.radio .small', 1)
        ui.see('.radio .standby b', '125.625')
        ui.click('.radio .swap')
        ui.see('.radio .active b', '125.625')
        ui.check('Lua has it active', com(ui)['active'] == 125625)
        ui.js('const e = document.querySelector(".radio .entry"); e.value = "99.5"; '
              'e.dispatchEvent(new Event("input", { bubbles: true })); return true')
        ui.click('.radio .set')
        ui.see('.bnf-mfd .status.warn', '~outside 118.000')
        ui.click('.radio .vol-down')
        ui.wait_lua('volume went down', '%s.volume < %s' % (COM, was['volume']) if was['volume'] > 0 else 'true', 5)
        ui.click('.radio .sq')
        ui.wait_lua('squelch switched', '%s.squelch == %s' % (COM, json.dumps(not was['squelch'])), 5)
        for sel in ('.radio .talk', '.radio .heard'):
            ui.check(sel + ' says something', bool(ui.text(sel)))
        # a frequency from INFO: the first of the nearest airports that lists one in the COM band (none: skipped)
        found = False
        for n in range(8):
            ui.click('.bnf-mfd .tab', 'NRST')
            ident = ui.js('await until(() => find(".nrst .airport", null).length, 3); '
                          'const a = find(".nrst .airport", null)[%d]; '
                          'return a ? a.querySelector(".ident").textContent.trim() : null' % n)
            if not ident:
                break
            ui.click('.nrst .airport .ident', ident)
            ui.click('.bnf-mfd .softkey', 'INFO')
            found = ui.js('return !!(await until(() => find(".info .frq.tune", null).length, 1.5))')
            if found:
                break
        if found:
            want = ui.text('.info .frq.tune .mhz')
            ui.click('.info .frq.tune')
            ui.wait_lua('INFO put %s in standby' % want, '%s.standby == %d' % (COM, round(float(want) * 1000)), 5)
        else:
            print('    (no COM frequency on INFO here: not checked)')
    finally:
        for cmd in ('active', 'standby', 'volume'):
            ui.lua("beamngFlight_core.radio('%s', %s)" % (cmd, was[cmd]))
        ui.lua("beamngFlight_core.radio('squelch', %s)" % json.dumps(was['squelch']))
        ui.click('.bnf-mfd .tab', 'MAP')
