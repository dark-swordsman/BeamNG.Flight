"""EDIT LAYOUT: starts from the dock, shows a handle on every instrument, ends with DONE; nothing moves by itself."""

PLACES = 'return JSON.stringify([...document.querySelectorAll(".bnf-placed")].map(e => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width].map(Math.round) }))'


def run(ui):
    before = ui.js(PLACES)
    ui.click('.bnf-dock .icon')
    ui.click('.bnf-dock .tab', 'EDIT LAYOUT')
    ui.see('.editbar b', 'EDIT LAYOUT')
    for part in ('~PFD', '~AUTOPILOT', '~MFD'):
        ui.see('.bnf-placed .label', part)
    ui.click('.editbar .bnf-btn', 'DONE')
    ui.gone('.editbar')
    if ui.js('return find(".bnf-dock .bar", null).length > 0'):
        ui.click('.bnf-dock .icon')
    ui.check('every part where it was', ui.js(PLACES) == before)
