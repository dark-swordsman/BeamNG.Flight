// BeamNG.Flight Autopilot panel: buttons for beamngFlight_core.ap(cmd, arg) (lua/ge/extensions/beamngFlight/
// autopilot.lua), state from the 'BeamNGFlightState' event's `ap` part (SI units; shown in ft, ft/min, degrees).
// Buttons only, no text fields: nothing here needs the keyboard.
angular.module('beamng.apps')
.directive('beamngFlightAp', [function () {
  var FT = 3.280840, FPM = 196.850394
  var BOX = 'background:rgba(10,12,16,0.82);color:#eef1f4;border-radius:4px;font-size:13px;line-height:1.3;'
  var BTN = 'display:inline-block;cursor:pointer;user-select:none;text-align:center;border-radius:3px;' +
    'border:1px solid rgba(255,255,255,0.2);background:rgba(255,255,255,0.08);padding:2px 6px;font-size:12px;'
  var MODE = BTN + 'width:44px;font-weight:bold;'
  function row (label, cmd, value, steps, sync) {
    return '<div style="display:flex;align-items:center;gap:4px;margin-top:5px;">' +
      '<span ng-click="ap(\'' + cmd + '\')" style="' + MODE + '" ng-style="modeStyle(\'' + label + '\')">' + label + '</span>' +
      '<span style="width:70px;text-align:right;color:#00e5ff;font-weight:bold;">' + value + '</span>' +
      steps.map(function (s) {
        return '<span ng-click="ap(\'' + s[0] + '\', ' + s[1] + ')" style="' + BTN + '">' + (s[1] > 0 ? '+' : '−') + Math.abs(s[1]) + '</span>'
      }).join('') +
      (sync ? '<span ng-click="ap(\'' + sync + '\')" style="' + BTN + '" title="set to the current value">SYNC</span>' : '') +
      '</div>'
  }
  return {
    template:
      '<div class="bngApp" style="width:100%;height:100%;background:transparent;box-shadow:none;">' +
        '<div style="' + BOX + 'padding:6px 8px;height:100%;box-sizing:border-box;">' +
          '<div style="display:flex;align-items:center;gap:8px;">' +
            '<span ng-click="ap(\'toggle\')" style="' + MODE + 'width:60px;" ng-style="apStyle()">AP</span>' +
            '<span style="flex:1;opacity:.8;font-size:12px;">{{ s.engaged ? (s.profile || "") : (s.pending ? "engaging…" : "off") }}</span>' +
          '</div>' +
          row('HDG', 'hdg', '{{ hdgText() }}', [['hdgBug', -10], ['hdgBug', -1], ['hdgBug', 1], ['hdgBug', 10]], 'hdgSync') +
          row('ALT', 'alt', '{{ altText() }}', [['altBug', -1000], ['altBug', -100], ['altBug', 100], ['altBug', 1000]], 'altSync') +
          row('VS', 'vs', '{{ vsText() }}', [['vsBug', -500], ['vsBug', -100], ['vsBug', 100], ['vsBug', 500]], null) +
          '<div ng-if="s.msg" style="margin-top:6px;font-size:11px;opacity:.8;">{{ s.msg }}</div>' +
          '<div ng-if="!have" style="margin-top:6px;font-size:11px;opacity:.6;">Waiting for beamngFlight_core…</div>' +
        '</div>' +
      '</div>',
    replace: true,
    link: function (scope) {
      'use strict'
      scope.s = {}
      scope.have = false

      scope.ap = function (cmd, arg) {
        bngApi.engineLua('if beamngFlight_core then beamngFlight_core.ap(' + JSON.stringify(cmd) +
          (arg !== undefined ? ', ' + Number(arg) : '') + ') end')
      }
      function on (mode) {
        var s = scope.s
        if (!(s.engaged || s.pending)) return false
        return mode === 'HDG' ? s.lat === 'HDG' : s.vert === mode
      }
      scope.modeStyle = function (mode) {
        return on(mode) ? { background: '#2e7d32', borderColor: '#66bb6a' } : {}
      }
      scope.apStyle = function () {
        var s = scope.s
        return s.engaged ? { background: '#2e7d32', borderColor: '#66bb6a' } : s.pending ? { background: '#8d6e00' } : {}
      }
      function n (x) { return typeof x === 'number' && isFinite(x) }
      scope.hdgText = function () { return n(scope.s.hdg) ? ('00' + Math.round(scope.s.hdg) % 360).slice(-3) + '°' : '---' }
      scope.altText = function () { return n(scope.s.alt) ? Math.round(scope.s.alt * FT) + ' ft' : '---' }
      scope.vsText = function () {
        if (!n(scope.s.vs)) return '---'
        var v = Math.round(scope.s.vs * FPM / 10) * 10
        return (v > 0 ? '+' : '') + v
      }

      scope.$on('BeamNGFlightState', function (e, data) {
        if (!data || !data.ap) return
        scope.$evalAsync(function () { scope.s = data.ap; scope.have = true })
      })
      function hello (o) { bngApi.engineLua('if beamngFlight_core then beamngFlight_core.hello(' + o + ') end') }
      hello(true)
      var again = setInterval(function () { hello(true) }, 2000)
      // (no hello(false) on close: the PFD may still be open; the core times the panels out by itself)
      scope.$on('$destroy', function () { clearInterval(again) })
    }
  }
}]);
