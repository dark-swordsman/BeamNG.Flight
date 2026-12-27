"""Getting Started: opens from SETTINGS and from HELP, and closes; its layout button leads to UI LAYOUTS."""


def run(ui):
    close(ui)
    ui.click('.bnf-dock .icon')
    ui.click('.bnf-dock .bnf-btn', 'SETTINGS')
    ui.click('.settings .tab', 'GENERAL')
    ui.click('.settings .bnf-btn', 'OPEN GETTING STARTED')
    ui.gone('.settings')
    ui.see('.bnf-window .head b', 'GETTING STARTED')
    ui.click('.bnf-window .foot .bnf-btn', 'CLOSE')
    ui.gone('.bnf-window')
    ui.click('.bnf-mfd .tab', 'HELP')
    if not ui.js('return find(".help .menu .item", null).length > 0'):   # (it stays as it was last left)
        ui.click('.help .burger')
    ui.click('.help .menu .item', nth=0)
    if ui.js('return find(".help .menu .item", null).length > 0'):
        ui.click('.help .burger')
    ui.click('.help a.open')
    ui.see('.bnf-window .head b', 'GETTING STARTED')
    ui.click('.bnf-window .bnf-btn', 'CHOOSE A LAYOUT…')
    ui.see('.settings .tab.on', 'UI LAYOUTS')
    close(ui)
    ui.click('.bnf-mfd .tab', 'MAP')


def close(ui):
    """whatever windows are open, closed (at most a few)"""
    for _ in range(3):
        if not ui.js('return find(".bnf-window", null).length > 0'):
            return
        ui.click('.bnf-window .head .bnf-btn')
    ui.gone('.bnf-window')
