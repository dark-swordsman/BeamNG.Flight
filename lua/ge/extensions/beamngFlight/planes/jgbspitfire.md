# Spitfire (vehicle `jgbspitfire`, mod `jgbspitfire.zip`)

- (2026-12-05) No flight controller: `input_actions_spitfire.json` sets `electrics.pitch / roll / yaw` straight from the
  bindings, and the control surface hydros read `pitch` / `roll` / `yaw`. Nothing rewrites them every frame.
- Signs from its bindings: "Elevators Up" `pitch = -VALUE`, "Ailerons Right" `roll = +VALUE`. Unverified in flight.
- Own Lua: `vehicles/jgbspitfire/lua/spitfire_lua.lua`, a gun controller (`agentygun_spitfire`). Propeller via
  `propspit` electrics.
