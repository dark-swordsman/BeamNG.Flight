"""MFD: every page opens from its tab and shows something; ZERO RA is in reach; folding keeps only the bars."""

PAGES = ['FPL', 'PLANS', 'NRST', 'DTO', 'INFO', 'RADIO', 'UTIL', 'SYS', 'HELP', 'MAP']


def run(ui):
    for page in PAGES:
        ui.click('.bnf-mfd .tab', page)
        ui.see('.bnf-mfd .tab.on', page)
        filled = ui.js('return !!(await until(() => { const b = document.querySelector(".bnf-mfd .body"); '
                       'return b && (b.textContent.trim() || b.querySelector("canvas")) }, 5))')
        ui.check(page + ' shows something', filled)
    # what the first flight needs, without scrolling: the wheel moves the cursor on SYS
    ui.click('.bnf-mfd .tab', 'SYS')
    ui.reachable('.sys .bnf-btn', 'ZERO RA')
    ui.click('.bnf-mfd .tab', 'MAP')
    ui.click('.bnf-mfd .minimize')
    ui.gone('.bnf-mfd .softkeys')
    ui.click('.bnf-mfd .minimize')
    ui.see('.bnf-mfd .softkeys')
