"""In a vehicle whose controls we don't know (#169): the instruments read, the autopilot stays off and says why.

Uses the vehicle the player is in; to check a plane like that, spawn one first (e.g. the Mirage, vehicle `mirage`).
In a plane we do know, it checks only that the instruments read."""


def run(ui):
    ui.wait_lua('the vehicle side sends its readings',
                "(function() local s = beamngFlight_core.getState() return s and s.fields.pitch ~= nil and s.fields.ias ~= nil "
                "and s.fields.roll ~= nil and s.plane ~= nil end)()")
    known = ui.lua('beamngFlight_core.getState().plane')
    print('    vehicle %s, controls known: %s' % (ui.lua('beamngFlight_core.getState().model'), known))
    ui.see('.bnf-pfd')
    if known:
        return
    ui.see('.bnf-ap .hint', "~doesn't know the controls")
    ui.click('.bnf-ap .mode', 'AP')
    ui.see('.bnf-ap .msg', "~controls aren't known")
    ui.check('the autopilot stayed off', ui.lua("package.loaded['beamngFlight/autopilot'].ui().engaged") is not True)
