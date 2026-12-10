// Mod Dev Tools (development only, never released): reload single Lua extensions of our mods without Ctrl+L, which
// also restarts much of BeamNG.Earth. GE extensions via extensions.reload (unload + load, common/extensions.lua); the
// current vehicle's extensions the same way inside its VM. Everything goes through bngApi.engineLua. Testing switches
// (infinite fuel, autopilot trace, cabin filter, BeamNG.Earth CPUs) live in beamngFlightDev_tools (lua/ge/extensions/beamngFlightDev/tools.lua).
// Fuel: Empty / Half / Full set every fuel tank to that share of its capacity (beamngFlightDev_tools.setFuelLoad).
// The flight recorder switch starts / stops beamngFlightDev_recorder (recorder.lua, #120) at its default rate; the
// charts, a label and the rate are on the debug server's page, http://127.0.0.1:51918/flight.
angular.module('beamng.apps')
.directive('flightDevTools', [function () {
  var PREFIXES = ['beamngFlight_', 'darksTweaks_']   // whose extensions to list
  var BOX = 'background:rgba(10,12,16,0.85);color:#eef1f4;border-radius:4px;font-size:13px;line-height:1.35;pointer-events:auto;'
  var BTN = 'cursor:pointer;padding:1px 8px;border-radius:3px;background:rgba(255,255,255,0.12);border:1px solid rgba(255,255,255,0.2);font-size:12px;'
  return {
    template:
      '<div class="bngApp" style="width:100%;height:100%;background:transparent;box-shadow:none;overflow:visible;pointer-events:none;">' +
        '<div ng-click="open = !open" style="' + BOX + 'display:inline-flex;gap:8px;padding:4px 10px;cursor:pointer;user-select:none;">' +
          '<span>Mod Dev Tools</span><span style="opacity:.6;">{{ open ? "▾" : "▸" }}</span></div>' +
        '<div ng-show="open" style="' + BOX + 'margin-top:4px;padding:6px 8px;width:100%;box-sizing:border-box;max-height:70vh;overflow-y:auto;">' +
          '<div style="opacity:.6;font-size:11px;margin-bottom:2px;">GE extensions</div>' +
          '<div ng-if="!ge.length" style="opacity:.6;">none loaded</div>' +
          '<div ng-repeat="n in ge track by n" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;font-family:monospace;font-size:12px;">{{ n }}</span>' +
            '<span ng-click="reloadGE(n)" style="' + BTN + '">Reload</span></div>' +
          '<div style="opacity:.6;font-size:11px;margin:6px 0 2px;">Vehicle {{ vehId || "(none)" }} extensions</div>' +
          '<div ng-if="!veh.length" style="opacity:.6;">none loaded</div>' +
          '<div ng-repeat="n in veh track by n" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;font-family:monospace;font-size:12px;">{{ n }}</span>' +
            '<span ng-click="reloadVeh(n)" style="' + BTN + '">Reload</span></div>' +
          '<div style="opacity:.6;font-size:11px;margin:6px 0 2px;">Testing</div>' +
          '<div ng-if="fuel === null" style="opacity:.6;">beamngFlightDev_tools not loaded</div>' +
          '<div ng-if="fuel !== null" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;">Infinite fuel</span>' +
            '<span ng-click="setFuel(!fuel)" style="' + BTN + '{{ fuel ? \'background:#2e7d32;border-color:#66bb6a;\' : \'\' }}">{{ fuel ? "On" : "Off" }}</span></div>' +
          '<div ng-if="fuelLoad" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;" title="every fuel tank set to the same share of its capacity; the weight follows">Fuel {{ fuelLoad.l | number:0 }} L ({{ fuelLoad.kg | number:0 }} kg) of {{ fuelLoad.capL | number:0 }}</span>' +
            '<span ng-click="setFuelLoad(0)" style="' + BTN + '">Empty</span>' +
            '<span ng-click="setFuelLoad(0.5)" style="' + BTN + '">Half</span>' +
            '<span ng-click="setFuelLoad(1)" style="' + BTN + '">Full</span></div>' +
          '<div ng-if="trace !== null" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;" title="the autopilot\'s detailed log line twice a second (for tuning); off: one summary line every 30 s">Autopilot trace</span>' +
            '<span ng-click="setTrace(!trace)" style="' + BTN + '{{ trace ? \'background:#2e7d32;border-color:#66bb6a;\' : \'\' }}">{{ trace ? "On" : "Off" }}</span></div>' +
          '<div ng-if="recorder" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;" title="writes the flight to a CSV in the user folder\'s beamng_flight_dev/flights/; charts at http://127.0.0.1:51918/flight">Flight recorder {{ recorder.on ? (recorder.rows + " rows") : "" }}</span>' +
            '<span ng-click="setRecorder(!recorder.on)" style="' + BTN + '{{ recorder.on ? \'background:#8e1f1f;border-color:#e05555;\' : \'\' }}">{{ recorder.on ? "Stop" : "Record" }}</span></div>' +
          '<div ng-if="cabin" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;" title="how muffled the sound is from inside (0: not at all, 1: full)">Cabin filter {{ cabin.value | number:2 }}{{ cabin.override ? "" : " (vehicle)" }}</span>' +
            '<span ng-click="cabinStep(-0.1)" style="' + BTN + '">−</span>' +
            '<span ng-click="cabinStep(0.1)" style="' + BTN + '">+</span>' +
            '<span ng-click="cabinDefault()" style="' + BTN + '{{ cabin.override ? \'\' : \'opacity:.4;\' }}">Default</span></div>' +
          '<div ng-if="cap" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;" title="{{ capTitle() }}">BeamNG.Earth CPUs <b>{{ capText() }}</b></span>' +
            '<span ng-if="cap.helper" ng-click="capStep(-1)" style="' + BTN + '">−</span>' +
            '<span ng-if="cap.helper" ng-click="capStep(1)" style="' + BTN + '">+</span>' +
            '<span ng-if="cap.helper" ng-click="capAuto()" style="' + BTN + '{{ cap.mode === \'auto\' ? \'background:#2e7d32;border-color:#66bb6a;\' : \'\' }}" title="lower the cap while the machine\'s CPU stays above 90 % (dev/cpucap.py)">AUTO</span>' +
            '<span ng-if="cap.helper" ng-click="capOff()" style="' + BTN + '{{ cap.mode === \'off\' ? \'opacity:.4;\' : \'\' }}">Off</span></div>' +
          '<div ng-if="cap.helper && cap.total != null" style="opacity:.6;font-size:11px;padding-left:2px;">CPU {{ cap.total | number:0 }} % · BeamNG.Earth {{ cap.earthCpus | number:1 }} CPUs</div>' +
          '<div ng-if="vis" style="display:flex;align-items:center;gap:6px;padding:2px 0;">' +
            '<span style="flex:1;" title="airport lights as if the visibility were this (#59: approach lights by day at 5 mi or less, flashers under 3, the ALSF-2 in full at 3/4 or less)">Lights visibility</span>' +
            '<span ng-repeat="o in VIS_OPTS" ng-click="setVis(o.m)" style="' + BTN + '{{ vis.m === o.m ? \'background:#2e7d32;border-color:#66bb6a;\' : \'\' }}">{{ o.label }}</span></div>' +
          '<div ng-if="msg" style="margin-top:6px;font-size:12px;color:{{ msgColor }};">{{ msg }}</div>' +
        '</div>' +
      '</div>',
    replace: true,
    link: function (scope, element) {
      'use strict'
      scope.open = false
      scope.ge = []
      scope.veh = []
      scope.vehId = null
      scope.fuel = null   // (null: the tools extension isn't loaded)
      scope.trace = null
      scope.cabin = null  // { value, override }
      scope.cap = null    // dev/cpucap.py's answer, { helper = false } while it doesn't answer
      scope.vis = null    // { m }: the airport lights' test visibility (m, or null: the weather's); null: no lights module
      scope.VIS_OPTS = [{ label: 'Weather', m: null }, { label: '4 mi', m: 6437 }, { label: '2 mi', m: 3219 },
        { label: '½ mi', m: 805 }]
      var LIGHTS = 'package.loaded["beamngFlight/lights"]'

      // the game's app frame clips its content: let the open list hang below it
      // and takes every click inside its box (an interactive app's), which covered other apps' parts under its empty
      // space (found with #9): only the button and the list take clicks (BOX). At link time the element may not be in
      // the page yet, so done again a moment later.
      function unblock () {
        var host = element[0].closest ? element[0].closest('.ui-app-host') : null
        if (!host) return
        host.style.overflow = 'visible'
        for (var el = element[0], i = 0; el && i < 6; el = el.parentElement, i++) {   // (the game's wrappers up to the host)
          el.style.pointerEvents = 'none'
          if (el === host) break
        }
      }
      unblock(); setTimeout(unblock, 0); setTimeout(unblock, 1000)

      function arr (x) { return !x ? [] : Array.isArray(x) ? x : Object.keys(x).map(function (k) { return x[k] }) }
      function ours (n) { return PREFIXES.some(function (p) { return n.indexOf(p) === 0 }) }
      function lua (s) { return JSON.stringify(s) }   // (a JSON string is a valid Lua string for these names)
      function say (text, ok) {
        scope.$evalAsync(function () {
          scope.msg = new Date().toLocaleTimeString() + ' ' + text
          scope.msgColor = ok ? '#8fd18f' : '#f88'
        })
      }

      var prefixesLua = '{' + PREFIXES.map(lua).join(',') + '}'
      function refresh () {
        bngApi.engineLua('extensions.getLoadedExtensionsNames(true)', function (names) {
          scope.$evalAsync(function () { scope.ge = arr(names).filter(ours) })
        })
        // the vehicle VM lists its own and sends them back through GE as a UI event
        var vehCode =
          'local n = {} for _, x in ipairs(extensions.getLoadedExtensionsNames(true)) do ' +
          'for _, p in ipairs(' + prefixesLua + ') do if x:sub(1, #p) == p then n[#n + 1] = string.format("%q", x) end end end ' +
          'obj:queueGameEngineLua("guihooks.trigger(\'FlightDevVehExts\', {id = " .. obj:getID() .. ", names = {" .. table.concat(n, ",") .. "}})")'
        bngApi.engineLua('beamngFlightDev_tools and beamngFlightDev_tools.infiniteFuel()', function (on) {
          scope.$evalAsync(function () { scope.fuel = on === true || on === false ? on : null })
        })
        bngApi.engineLua('beamngFlightDev_tools and beamngFlightDev_tools.apTrace()', function (on) {
          scope.$evalAsync(function () { scope.trace = on === true || on === false ? on : null })
        })
        bngApi.engineLua('beamngFlightDev_tools and beamngFlightDev_tools.fuelLoad()', function (f) {
          scope.$evalAsync(function () { scope.fuelLoad = f && typeof f.l === 'number' ? f : null })
        })
        bngApi.engineLua('beamngFlightDev_recorder and beamngFlightDev_recorder.status()', function (r) {
          scope.$evalAsync(function () { scope.recorder = r && typeof r === 'object' ? r : null })
        })
        bngApi.engineLua('beamngFlightDev_tools and beamngFlightDev_tools.cpuCap()', function (c) {
          scope.$evalAsync(function () { scope.cap = c && typeof c === 'object' ? c : null })
        })
        bngApi.engineLua('beamngFlightDev_tools and beamngFlightDev_tools.cabinFilter()', function (c) {
          scope.$evalAsync(function () { scope.cabin = c && typeof c.value === 'number' ? c : null })
        })
        // (a call with a callback must be one expression: the game wraps it in guihooks.trigger(..., <it>))
        bngApi.engineLua(LIGHTS + ' and { m = ' + LIGHTS + '.status().testVisM or false }', function (v) {
          scope.$evalAsync(function () { scope.vis = v && typeof v === 'object' ? { m: v.m === false ? null : v.m } : null })
        })
        bngApi.engineLua('local v = getPlayerVehicle(0); if v then v:queueLuaCommand(' + lua(vehCode) + ') ' +
          'else guihooks.trigger("FlightDevVehExts", {}) end')
      }
      scope.$on('FlightDevVehExts', function (e, data) {
        scope.$evalAsync(function () {
          scope.vehId = data && data.id
          scope.veh = arr(data && data.names)
        })
      })

      scope.reloadGE = function (n) {
        bngApi.engineLua('extensions.reload(' + lua(n) + ')')
        setTimeout(function () {
          bngApi.engineLua('extensions.isExtensionLoaded(' + lua(n) + ')', function (loaded) {
            say(loaded ? n + ' reloaded' : n + ' did not load again: see the log', loaded)
            refresh()
          })
        }, 300)
      }
      scope.reloadVeh = function (n) {
        bngApi.engineLua('local v = getPlayerVehicle(0); if v then v:queueLuaCommand(' +
          lua('extensions.reload(' + lua(n) + ')') + ') end')
        say(n + ' reloaded in the vehicle (check the log for errors)', true)
        setTimeout(refresh, 300)
      }

      scope.setFuel = function (on) {
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setInfiniteFuel(' + on + ') end')
        say('infinite fuel ' + (on ? 'on' : 'off'), true)
        setTimeout(refresh, 200)
      }

      scope.setFuelLoad = function (r) {
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setFuelLoad(' + r + ') end')
        say('fuel ' + (r === 0 ? 'empty' : r === 1 ? 'full' : Math.round(r * 100) + ' %'), true)
        setTimeout(refresh, 500)
      }

      scope.setRecorder = function (on) {
        bngApi.engineLua('if beamngFlightDev_recorder then beamngFlightDev_recorder.' + (on ? 'start()' : 'stop()') + ' end')
        say('flight recorder ' + (on ? 'on' : 'off'), true)
        setTimeout(refresh, 200)
      }

      scope.setTrace = function (on) {
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setApTrace(' + on + ') end')
        say('autopilot trace ' + (on ? 'on' : 'off'), true)
        setTimeout(refresh, 200)
      }

      scope.cabinStep = function (by) {
        var v = Math.round(Math.max(0, Math.min(1, scope.cabin.value + by)) * 10) / 10
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setCabinFilter(' + v + ') end')
        scope.cabin = { value: v, override: true }
      }
      scope.capText = function () {
        var c = scope.cap
        if (!c.helper) return 'helper not running'
        var n = c.cpus == null ? 'no cap' : c.cpus
        var t = c.mode === 'auto' ? 'AUTO (' + n + ')' : c.mode === 'off' ? 'off (no cap)' : n
        return c.error ? t + ' (' + c.error + ')' : t
      }
      scope.capTitle = function () {
        var c = scope.cap
        if (!c.helper) return 'start BeamNG.Earth with dev/earth.sh (or run dev/cpucap.py)'
        return 'cgroup ' + (c.cgroup || '?') + ', cpu.max ' + (c.applied || '?')
      }
      scope.capStep = function (by) {
        var n = Math.max(1, (scope.cap.cpus == null ? 8 : scope.cap.cpus) + by)
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setCpuCap(' + n + ') end')
        scope.cap.cpus = n
        scope.cap.mode = 'manual'
        setTimeout(refresh, 300)
      }
      scope.capAuto = function () {
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setCpuCap("auto") end')
        scope.cap.mode = 'auto'
        setTimeout(refresh, 300)
      }
      scope.capOff = function () {
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setCpuCap(nil) end')
        scope.cap.cpus = null
        scope.cap.mode = 'off'
        setTimeout(refresh, 300)
      }
      scope.setVis = function (m) {
        bngApi.engineLua('local L = ' + LIGHTS + ' if L and L.setTestVisibility then L.setTestVisibility(' + (m === null ? 'nil' : m) + ') end')
        say('lights visibility: ' + (m === null ? "the weather's" : m + ' m'), true)
        scope.vis = { m: m }
        setTimeout(refresh, 300)
      }
      scope.cabinDefault = function () {
        bngApi.engineLua('if beamngFlightDev_tools then beamngFlightDev_tools.setCabinFilter(nil) end')
        say("cabin filter: the vehicle's own", true)
        setTimeout(refresh, 300)
      }

      refresh()
      var again = setInterval(function () { if (scope.open) refresh() }, 1000)
      scope.$watch('open', function (o) { if (o) refresh() })
      scope.$on('$destroy', function () { clearInterval(again) })
    }
  }
}]);
