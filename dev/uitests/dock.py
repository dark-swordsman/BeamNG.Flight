"""The dock: a mouse reaches the icon; each tab hides and shows its instrument."""

PARTS = [('PFD', '.bnf-pfd'), ('AP', '.bnf-ap'), ('MFD', '.bnf-mfd')]


def run(ui):
    ui.reachable('.bnf-dock .icon')
    ui.click('.bnf-dock .icon')
    for label, sel in PARTS:
        ui.see(sel)
        ui.click('.bnf-dock .tab', label)
        ui.gone(sel)
        ui.click('.bnf-dock .tab', label)
        ui.see(sel)
    ui.click('.bnf-dock .icon')
    ui.gone('.bnf-dock .bar')
