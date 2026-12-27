"""SYS, NETWORK: JOIN stores the address and name and says how the link is; LEAVE clears the address.

Uses an address nobody answers on (127.0.0.1, a closed port), then puts back what was stored."""
import json

STORED = "package.loaded['beamngFlight/settings'].get()"


def run(ui):
    before = {k: ui.lua('%s.%s' % (STORED, k)) for k in ('netServer', 'netName')}
    try:
        ui.lua("beamngFlight_core.settings('set', 'netServer', nil)")
        ui.lua("beamngFlight_core.settings('get')")
        ui.click('.bnf-mfd .tab', 'SYS')
        ui.click('.bnf-mfd .softkey', 'NETWORK')
        ui.see('.net-status', 'not joined')
        ui.fill('.net-server', '127.0.0.1:9')
        ui.fill('.net-name', 'Test Pilot')
        ui.click('.net-join', 'JOIN')
        ui.see('.net-join', 'UPDATE')
        ui.gone('.net-status', 'not joined')
        ui.check('address stored', ui.lua(STORED + '.netServer') == '127.0.0.1:9')
        ui.check('name stored', ui.lua(STORED + '.netName') == 'Test Pilot')
        print('    status shown: ' + str(ui.text('.net-status')))
        ui.click('.net-leave')
        ui.see('.net-status', 'not joined')
        ui.check('address cleared', ui.lua(STORED + '.netServer') is None)
    finally:
        for k, v in before.items():
            ui.lua("beamngFlight_core.settings('set', '%s', %s)" % (k, 'nil' if v is None else json.dumps(v)))
        ui.lua("beamngFlight_core.settings('get')")
        ui.click('.bnf-mfd .softkey', 'SETUP')
        ui.click('.bnf-mfd .tab', 'MAP')
