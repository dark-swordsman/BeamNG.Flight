// BeamNG.Flight: all flight instruments in one app that covers the screen (transparent; only the instruments take
// clicks). Instruments, each placed by LAYOUT below:
//   PFD        a canvas drawing the flight state (fields in SI units and degrees, see fields.lua)
//   autopilot  buttons for beamngFlight_core.ap(cmd, arg) (lua/ge/extensions/beamngFlight/autopilot.lua)
//   airports   the nearest airports and direct-to: beamngFlight_core.airport(cmd, arg) (beamngFlight/direct.lua);
//              the list comes as 'BeamNGFlightAirports' about once a second
// State comes from beamngFlight_core (lua/ge/extensions/beamngFlight/core.lua) as 'BeamNGFlightState'. Units are
// converted here: knots, feet, ft/min.
angular.module('beamng.apps')
.directive('beamngFlight', [function () {
  var BUILD = 'flight 12'

  // Values a user should be able to change (a settings panel will override these; docs/SETTINGS.md lists them all)
  var SETTINGS = {
    pfdHeightVh: 28,                 // PFD height, % of the screen's height (bottom middle)
    buttonSteps: { hdg: [1, 10], alt: [100, 1000], vs: [100, 500] },   // the panel's step buttons
    wheelLadders: { hdg: [1, 5], alt: [10, 50], vs: [10, 30] },        // pill scroll wheel steps, smallest first
    wheelSlowMs: 250,                // a notch this long after the last: one step down
    wheelResetMs: 1000,              // this long: back to the smallest step
    wheelFastRun: 7,                 // this many quick notches in a row: one step up
    messageMs: 4000                  // how long a panel message (e.g. "no airport XYZ") stays up
  }
  var W = 500, H = 360
  var KT = 1.943844, FT = 3.280840, FPM = 196.850394

  // layout (logical px)
  var ATT = { x: 95, y: 30, w: 290, h: 250 }          // attitude
  var CX = ATT.x + ATT.w / 2, CY = ATT.y + ATT.h / 2
  var SPD = { x: 22, y: 40, w: 62, h: 230 }           // speed tape
  var ALT = { x: 396, y: 40, w: 66, h: 230 }          // altitude tape
  var VSI = { x: 468, y: 60, w: 26, h: 190 }          // vertical speed
  var HDG = { x: 95, y: 288, w: 290, h: 34 }          // heading tape
  var PX_PER_DEG = 4                                  // pitch scale
  var BANK_R = 112

  var C = {
    sky: '#2f6fb4', ground: '#7a5230', line: '#ffffff', tape: 'rgba(20,24,30,0.78)', text: '#eef1f4',
    box: '#000000', sym: '#ffd400', dim: 'rgba(238,241,244,0.6)', bad: '#f44336', dto: '#e040fb',
    ok: '#4caf50', inactive: '#ffb300', error: '#f44336', bug: '#00e5ff', mode: '#4caf50'
  }

  // where each instrument sits on the screen (CSS); the PFD keeps its 500:360 shape
  var PFD_H = SETTINGS.pfdHeightVh + 'vh', PFD_W = 'calc(' + PFD_H + ' * 500 / 360)'
  var LAYOUT = {
    pfd: 'left:50%;bottom:1vh;height:' + PFD_H + ';width:' + PFD_W + ';transform:translateX(-50%);',
    ap: 'bottom:1vh;right:calc(50% + ' + PFD_W + ' / 2 + 12px);width:330px;',
    apt: 'bottom:1vh;left:calc(50% + ' + PFD_W + ' / 2 + 12px);width:330px;'
  }

  var BOX = 'background:rgba(10,12,16,0.82);color:#eef1f4;border-radius:4px;font-size:13px;line-height:1.3;'
  var BTN = 'display:inline-block;cursor:pointer;user-select:none;text-align:center;border-radius:3px;' +
    'border:1px solid rgba(255,255,255,0.2);background:rgba(255,255,255,0.08);padding:2px 6px;font-size:12px;'
  var MODE = BTN + 'width:48px;font-weight:bold;'
  var PILL = 'display:inline-block;width:84px;box-sizing:border-box;text-align:center;border-radius:11px;padding:2px 8px;' +
    'background:rgba(0,229,255,0.10);border:1px solid rgba(0,229,255,0.45);color:#00e5ff;font-weight:bold;'
  var STEP = BTN + 'min-width:40px;box-sizing:border-box;'
  // one row: mode button, the bug in a pill, a +/- toggle for the step buttons, the steps, SYNC (or a gap the size of it)
  // ladder: the scroll wheel's steps on this bug's pill, smallest first (see the wheel handler)
  function row (label, cmd, value, bug, steps, sync, ladder) {
    var key = bug
    return '<div style="display:flex;align-items:center;gap:4px;margin-top:5px;">' +
      '<span ng-click="ap(\'' + cmd + '\')" style="' + MODE + '" ng-style="modeStyle(\'' + label + '\')">' + label + '</span>' +
      '<span data-bug="' + bug + '" data-ladder="' + ladder.join(',') + '" style="' + PILL + 'cursor:ns-resize;" title="scroll to change: faster scrolling takes bigger steps (Shift: the biggest)">' + value + '</span>' +
      '<span ng-click="flip(\'' + key + '\')" style="' + BTN + 'width:26px;font-weight:bold;" title="step direction">{{ sign.' + key + ' > 0 ? "+" : "−" }}</span>' +
      steps.map(function (n) {
        return '<span ng-click="ap(\'' + bug + '\', sign.' + key + ' * ' + n + ')" style="' + STEP + '">' + n + '</span>'
      }).join('') +
      (sync ? '<span ng-click="ap(\'' + sync + '\')" style="' + BTN + 'width:46px;box-sizing:border-box;" title="set to the current value">SYNC</span>'
        : '<span style="display:inline-block;width:46px;"></span>') +
      '</div>'
  }
  return {
    template:
      '<div class="bngApp" style="position:relative;width:100%;height:100%;background:transparent;box-shadow:none;pointer-events:none;">' +
        '<canvas class="bnf-pfd" style="position:absolute;display:block;' + LAYOUT.pfd + '"></canvas>' +
        '<div class="bnf-ap" style="position:absolute;pointer-events:auto;' + LAYOUT.ap + BOX + 'padding:6px 8px;box-sizing:border-box;">' +
          '<div style="display:flex;align-items:center;gap:8px;">' +
            '<span ng-click="ap(\'toggle\')" style="' + MODE + 'width:60px;" ng-style="apStyle()">AP</span>' +
            '<span style="flex:1;opacity:.8;font-size:12px;">{{ s.engaged ? (s.profile || "") : (s.pending ? "engaging…" : "off") }}</span>' +
          '</div>' +
          row('HDG', 'hdg', '{{ hdgText() }}', 'hdgBug', SETTINGS.buttonSteps.hdg, 'hdgSync', SETTINGS.wheelLadders.hdg) +
          row('ALT', 'alt', '{{ altText() }}', 'altBug', SETTINGS.buttonSteps.alt, 'altSync', SETTINGS.wheelLadders.alt) +
          row('VS', 'vs', '{{ vsText() }}', 'vsBug', SETTINGS.buttonSteps.vs, null, SETTINGS.wheelLadders.vs) +
          '<div ng-if="s.msg" style="margin-top:6px;font-size:11px;opacity:.8;">{{ s.msg }}</div>' +
        '</div>' +
        '<div class="bnf-apt" style="position:absolute;pointer-events:auto;' + LAYOUT.apt + BOX + 'padding:6px 8px;box-sizing:border-box;">' +
          '<div style="display:flex;align-items:center;gap:6px;">' +
            '<b style="letter-spacing:.05em;">AIRPORTS</b>' +
            '<span style="flex:1;opacity:.7;font-size:11px;">{{ apt.reason || "" }}</span>' +
            '<span ng-click="showAll()" style="' + BTN + '" ng-style="apt.showAll ? {background:\'#2e7d32\'} : {}" title="show heliports too">+HELI</span>' +
          '</div>' +
          '<div ng-if="dto" style="display:flex;align-items:center;gap:6px;margin-top:5px;color:#e040fb;font-weight:bold;">' +
            '<span style="flex:1;" title="{{ dto.name }}">DTO {{ dto.ident }} · {{ brgText(dto.brg) }} · {{ nmText(dto.dist) }} · {{ etaText(dto.eta) }}</span>' +
            '<span ng-click="airport(\'hdg\')" style="' + BTN + 'color:#eef1f4;" title="set the heading bug to the bearing">HDG</span>' +
            '<span ng-click="airport(\'clear\')" style="' + BTN + 'color:#eef1f4;" title="clear direct-to">✕</span>' +
          '</div>' +
          '<div style="display:flex;gap:4px;margin-top:5px;">' +
            '<input type="text" ng-model="apt.code" ng-keydown="$event.keyCode === 13 && go()" placeholder="ident, ICAO or IATA" spellcheck="false" ' +
              'style="flex:1;min-width:0;background:rgba(255,255,255,0.08);color:#eef1f4;border:1px solid rgba(255,255,255,0.2);border-radius:3px;padding:2px 6px;font-size:12px;text-transform:uppercase;">' +
            '<span ng-click="go()" style="' + BTN + '">DTO</span>' +
          '</div>' +
          '<div ng-if="apt.msg" style="margin-top:4px;font-size:11px;color:#ffb300;">{{ apt.msg }}</div>' +
          '<div ng-repeat="a in apt.airports" ng-click="airport(\'dto\', a.ident)" title="{{ a.name }}{{ a.city ? \' (\' + a.city + \')\' : \'\' }}: direct to" ' +
            'style="display:flex;gap:6px;margin-top:3px;cursor:pointer;font-size:12px;" ng-style="dto && dto.ident === a.ident ? {color:\'#e040fb\'} : {}">' +
            '<b style="width:58px;overflow:hidden;">{{ a.ident }}</b>' +
            '<span style="flex:1;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;opacity:.85;">{{ a.name }}</span>' +
            '<span style="width:44px;text-align:right;">{{ nmText(a.dist) }}</span>' +
            '<span style="width:34px;text-align:right;">{{ brgText(a.brg) }}</span>' +
            '<span style="width:46px;text-align:right;opacity:.7;">{{ a.rwyFt ? a.rwyFt + "\'" : (a.kind === "heliport" ? "H" : "") }}</span>' +
          '</div>' +
        '</div>' +
      '</div>',
    replace: true,
    link: function (scope, element) {
      'use strict'
      // cover the whole screen whatever the app layout saved for us (the game's app frame, .ui-app-host, sets its own
      // place and size and clips), and let clicks through everywhere but the instruments
      var host = element[0].closest ? element[0].closest('.ui-app-host') : null
      function cover () {
        if (!host) return
        var st = host.style
        st.position = 'fixed'; st.left = '0'; st.top = '0'; st.width = '100vw'; st.height = '100vh'
        st.overflow = 'visible'; st.pointerEvents = 'none'
      }
      cover()

      var canvas = element[0].querySelector('canvas.bnf-pfd')
      var ctx = canvas.getContext('2d')
      var state = null

      function num (x) { return typeof x === 'number' && isFinite(x) }
      function arr (x) { return !x ? [] : Array.isArray(x) ? x : Object.keys(x).map(function (k) { return x[k] }) }
      function wrap360 (d) { return ((d % 360) + 360) % 360 }
      function pad3 (d) { var s = String(Math.round(wrap360(d)) % 360); return ('00' + s).slice(-3) }

      function fit () {
        var dpr = window.devicePixelRatio || 1
        var cw = Math.max(1, Math.round(canvas.clientWidth * dpr)), ch = Math.max(1, Math.round(canvas.clientHeight * dpr))
        if (canvas.width !== cw || canvas.height !== ch) { canvas.width = cw; canvas.height = ch }
        var s = Math.min(cw / W, ch / H)
        ctx.setTransform(s, 0, 0, s, (cw - W * s) / 2, (ch - H * s) / 2)
      }

      function text (str, x, y, size, color, align, base) {
        ctx.font = 'bold ' + size + 'px sans-serif'
        ctx.fillStyle = color || C.text
        ctx.textAlign = align || 'center'
        ctx.textBaseline = base || 'middle'
        ctx.fillText(str, x, y)
      }

      function cross (r) {   // a failed instrument
        ctx.strokeStyle = C.bad; ctx.lineWidth = 3
        ctx.beginPath(); ctx.moveTo(r.x, r.y); ctx.lineTo(r.x + r.w, r.y + r.h)
        ctx.moveTo(r.x + r.w, r.y); ctx.lineTo(r.x, r.y + r.h); ctx.stroke()
      }

      function readout (x, y, w, h, str, align) {
        ctx.fillStyle = C.box; ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
        ctx.fillRect(x, y - h / 2, w, h); ctx.strokeRect(x, y - h / 2, w, h)
        text(str, align === 'left' ? x + 5 : x + w / 2, y, 17, C.text, align === 'left' ? 'left' : 'center')
      }

      // ---- attitude ------------------------------------------------------------------------------
      function attitude (f) {
        var pitch = f.pitch, roll = f.roll
        ctx.save()
        ctx.beginPath(); ctx.rect(ATT.x, ATT.y, ATT.w, ATT.h); ctx.clip()
        if (!num(pitch) || !num(roll)) {
          ctx.fillStyle = '#1b1f26'; ctx.fillRect(ATT.x, ATT.y, ATT.w, ATT.h)
          ctx.restore(); cross(ATT); return
        }
        ctx.translate(CX, CY)
        ctx.rotate(-roll * Math.PI / 180)
        ctx.save()
        ctx.translate(0, pitch * PX_PER_DEG)
        ctx.fillStyle = C.sky; ctx.fillRect(-600, -1200, 1200, 1200)
        ctx.fillStyle = C.ground; ctx.fillRect(-600, 0, 1200, 1200)
        ctx.strokeStyle = C.line; ctx.lineWidth = 2
        ctx.beginPath(); ctx.moveTo(-600, 0); ctx.lineTo(600, 0); ctx.stroke()
        // pitch ladder, around the current pitch only
        ctx.lineWidth = 1.5
        var lo = Math.ceil((pitch - 35) / 5) * 5, hi = Math.floor((pitch + 35) / 5) * 5
        for (var p = lo; p <= hi; p += 5) {
          if (p === 0 || p < -90 || p > 90) continue
          var y = -p * PX_PER_DEG, half = p % 10 === 0 ? 40 : 18
          ctx.beginPath(); ctx.moveTo(-half, y); ctx.lineTo(half, y); ctx.stroke()
          if (p % 10 === 0) {
            text(String(Math.abs(p)), -half - 14, y, 12, C.line)
            text(String(Math.abs(p)), half + 14, y, 12, C.line)
          }
        }
        ctx.restore()
        // sky pointer: turns with the horizon, points up into the sky
        ctx.fillStyle = C.line
        ctx.beginPath(); ctx.moveTo(0, -BANK_R + 2); ctx.lineTo(-8, -BANK_R + 15); ctx.lineTo(8, -BANK_R + 15); ctx.closePath(); ctx.fill()
        // slip: the bar under the pointer moves sideways with sideslip
        if (num(f.slip)) {
          var sx = Math.max(-14, Math.min(14, f.slip * 2))
          ctx.fillRect(-9 + sx, -BANK_R + 18, 18, 4)
        }
        ctx.restore()

        // fixed bank scale
        ctx.save()
        ctx.translate(CX, CY)
        ctx.strokeStyle = C.line; ctx.lineWidth = 2
        ctx.beginPath(); ctx.arc(0, 0, BANK_R, (-90 - 60) * Math.PI / 180, (-90 + 60) * Math.PI / 180); ctx.stroke()
        ;[-60, -45, -30, -20, -10, 10, 20, 30, 45, 60].forEach(function (a) {
          var r = a * Math.PI / 180, len = Math.abs(a) % 30 === 0 ? 12 : 7
          ctx.beginPath()
          ctx.moveTo(Math.sin(r) * BANK_R, -Math.cos(r) * BANK_R)
          ctx.lineTo(Math.sin(r) * (BANK_R + len), -Math.cos(r) * (BANK_R + len))
          ctx.stroke()
        })
        ctx.fillStyle = C.sym   // zero index
        ctx.beginPath(); ctx.moveTo(0, -BANK_R - 1); ctx.lineTo(-7, -BANK_R - 12); ctx.lineTo(7, -BANK_R - 12); ctx.closePath(); ctx.fill()
        // aircraft symbol
        ctx.strokeStyle = '#000'; ctx.lineWidth = 1; ctx.fillStyle = C.sym
        ;[[-75, -30], [30, 75]].forEach(function (seg) {
          ctx.fillRect(seg[0], -3, seg[1] - seg[0], 6); ctx.strokeRect(seg[0], -3, seg[1] - seg[0], 6)
        })
        ctx.fillRect(-4, -4, 8, 8); ctx.strokeRect(-4, -4, 8, 8)
        ctx.restore()
        ctx.restore()
      }

      // ---- tapes ---------------------------------------------------------------------------------
      // a vertical tape: value v at the middle, pxPer px per unit, a tick every `minor`, a label every `major`
      function vtape (r, v, pxPer, minor, major, side, label) {
        ctx.save()
        ctx.fillStyle = C.tape; ctx.fillRect(r.x, r.y, r.w, r.h)
        ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip()
        if (num(v)) {
          var mid = r.y + r.h / 2, span = r.h / 2 / pxPer
          ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
          for (var t = Math.ceil((v - span) / minor) * minor; t <= v + span; t += minor) {
            var y = mid - (t - v) * pxPer, isMajor = Math.round(t) % major === 0, len = isMajor ? 12 : 6
            var x0 = side === 'left' ? r.x + r.w - len : r.x
            ctx.beginPath(); ctx.moveTo(x0, y); ctx.lineTo(x0 + len, y); ctx.stroke()
            if (isMajor) text(label(t), side === 'left' ? r.x + r.w - 16 : r.x + 16, y, 12, C.text, side === 'left' ? 'right' : 'left')
          }
        }
        ctx.restore()
        if (!num(v)) cross(r)
      }

      function speed (f) {
        var kt = num(f.ias) ? f.ias * KT : null
        vtape(SPD, kt, 3, 5, 10, 'left', function (t) { return t < 0 ? '' : String(t) })
        readout(SPD.x - 4, SPD.y + SPD.h / 2, SPD.w + 4, 26, kt === null ? '---' : String(Math.max(0, Math.round(kt))))
        text('IAS kt', SPD.x + SPD.w / 2, SPD.y - 10, 11, C.dim)
        text('GS ' + (num(f.gs) ? Math.round(f.gs * KT) : '---'), SPD.x + SPD.w / 2, SPD.y + SPD.h + 12, 12, C.text)
      }

      // a bug: a cyan notch on a tape's inner edge, at offset px from its middle (pinned to the ends when off the tape)
      function bugMark (x, y, dir) {   // dir: +1 points right, -1 left, 0 points down (heading tape)
        ctx.fillStyle = C.bug
        ctx.beginPath()
        if (dir === 0) { ctx.moveTo(x - 7, y); ctx.lineTo(x + 7, y); ctx.lineTo(x + 7, y + 6); ctx.lineTo(x, y + 2); ctx.lineTo(x - 7, y + 6) }
        else { ctx.moveTo(x, y - 7); ctx.lineTo(x, y + 7); ctx.lineTo(x + 6 * dir, y + 7); ctx.lineTo(x + 2 * dir, y); ctx.lineTo(x + 6 * dir, y - 7) }
        ctx.closePath(); ctx.fill()
      }

      function altitude (f, from, ap) {
        var ft = num(f.alt) ? f.alt * FT : null
        vtape(ALT, ft, 0.25, 100, 100, 'right', function (t) { return t % 200 === 0 ? String(t) : '' })
        if (ap && num(ap.alt) && ft !== null) {
          var by = ALT.y + ALT.h / 2 - (ap.alt * FT - ft) * 0.25
          bugMark(ALT.x, Math.max(ALT.y + 7, Math.min(ALT.y + ALT.h - 7, by)), 1)
          text(String(Math.round(ap.alt * FT)), ALT.x + ALT.w / 2, ALT.y - 10, 13, C.bug)
        } else text('ALT ft', ALT.x + ALT.w / 2, ALT.y - 10, 11, C.dim)
        readout(ALT.x, ALT.y + ALT.h / 2, ALT.w + 4, 26, ft === null ? '-----' : String(Math.round(ft)))
        if (from.alt && from.alt !== 'earth') text('(' + from.alt + ')', ALT.x + ALT.w / 2, ALT.y + ALT.h + 12, 11, C.inactive)
      }

      function vsi (f, ap) {
        var r = VSI, mid = r.y + r.h / 2
        ctx.fillStyle = C.tape; ctx.fillRect(r.x, r.y, r.w, r.h)
        ctx.strokeStyle = C.dim; ctx.lineWidth = 1
        ;[-2000, -1000, -500, 500, 1000, 2000].forEach(function (m) {
          var y = mid - vsPx(m); ctx.beginPath(); ctx.moveTo(r.x, y); ctx.lineTo(r.x + 6, y); ctx.stroke()
        })
        ctx.beginPath(); ctx.moveTo(r.x, mid); ctx.lineTo(r.x + r.w, mid); ctx.stroke()
        if (!num(f.vs)) { cross(r); return }
        if (ap && ap.engaged && ap.vert === 'VS' && num(ap.vs)) bugMark(r.x + r.w, mid - vsPx(ap.vs * FPM), -1)
        var fpm = f.vs * FPM
        ctx.fillStyle = C.text
        var h = vsPx(fpm)
        ctx.fillRect(r.x + 9, h > 0 ? mid - h : mid, 8, Math.abs(h))
        text((fpm > 0 ? '+' : '') + Math.round(fpm / 10) * 10, r.x + r.w / 2, fpm >= 0 ? r.y - 10 : r.y + r.h + 10, 11, C.text)
      }
      // non-linear: half the height reaches 1000 ft/min, the rest up to 3000
      function vsPx (fpm) {
        var half = VSI.h / 2, a = Math.abs(fpm), px
        px = a <= 1000 ? a / 1000 * half * 0.6 : half * 0.6 + Math.min(1, (a - 1000) / 2000) * half * 0.4
        return fpm < 0 ? -px : px
      }

      function heading (f, from, ap) {
        var r = HDG, h = f.heading
        ctx.save()
        ctx.fillStyle = C.tape; ctx.fillRect(r.x, r.y, r.w, r.h)
        ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip()
        if (num(h)) {
          var pxPer = 3, span = r.w / 2 / pxPer, mid = r.x + r.w / 2
          ctx.strokeStyle = C.line; ctx.lineWidth = 1.5
          for (var t = Math.ceil((h - span) / 5) * 5; t <= h + span; t += 5) {
            var x = mid + (t - h) * pxPer, major = wrap360(t) % 10 === 0
            ctx.beginPath(); ctx.moveTo(x, r.y); ctx.lineTo(x, r.y + (major ? 10 : 5)); ctx.stroke()
            if (major) {
              var d = wrap360(t), lbl = { 0: 'N', 90: 'E', 180: 'S', 270: 'W' }[d]
              text(lbl || pad3(d), x, r.y + 22, 12, lbl ? C.sym : C.text)
            }
          }
        }
        ctx.restore()
        if (!num(h)) { cross(r); return }
        if (ap && num(ap.hdg)) {
          var off = ((ap.hdg - h + 540) % 360 - 180) * 3
          bugMark(r.x + r.w / 2 + Math.max(-r.w / 2 + 7, Math.min(r.w / 2 - 7, off)), r.y, 0)
        }
        var dto = state && state.dto
        if (dto && num(dto.brg)) {   // the direct-to bearing: a magenta diamond (pinned to the ends when off the tape)
          var doff = ((dto.brg - h + 540) % 360 - 180) * 3
          var dx = r.x + r.w / 2 + Math.max(-r.w / 2 + 6, Math.min(r.w / 2 - 6, doff))
          ctx.fillStyle = C.dto
          ctx.beginPath(); ctx.moveTo(dx, r.y + r.h - 12); ctx.lineTo(dx + 6, r.y + r.h - 6); ctx.lineTo(dx, r.y + r.h); ctx.lineTo(dx - 6, r.y + r.h - 6); ctx.closePath(); ctx.fill()
        }
        readout(CX - 28, r.y - 2, 56, 22, pad3(h) + '°')
        text(from.heading === 'earth' ? 'TRUE' : 'WORLD', r.x + r.w + 6, r.y + r.h / 2, 11,
          from.heading === 'earth' ? C.dim : C.inactive, 'left')
      }

      // direct-to under the heading tape: ident, bearing, distance, ETA
      function dtoLine (dto) {
        if (!dto) return
        var str = 'DTO ' + dto.ident + (num(dto.brg) ? '  ' + pad3(dto.brg) + '°  ' + nm(dto.dist) + ' nm  ' + eta(dto.eta) : '  no position')
        text(str, CX, HDG.y + HDG.h + 11, 12, C.dto)
      }
      function nm (m) { return num(m) ? (m / 1852 < 100 ? (m / 1852).toFixed(1) : String(Math.round(m / 1852))) : '---' }
      function eta (s) {
        if (!num(s)) return '--:--'
        var m = Math.round(s / 60)
        return m >= 60 ? Math.floor(m / 60) + 'h' + ('0' + m % 60).slice(-2) : m + ' min'
      }

      function corners (f) {
        text('AoA ' + (num(f.aoa) ? f.aoa.toFixed(1) + '°' : '---'), SPD.x - 4, 14, 13, C.text, 'left')
        text('G ' + (num(f.g) ? f.g.toFixed(1) : '---'), W - 6, 14, 13, C.text, 'right')
      }

      // the autopilot's mode line, top centre, in fixed columns (AP, lateral, vertical) so nothing moves as modes change:
      // modes in green when engaged
      var MODE_COLS = [CX - 92, CX - 22, CX + 66]   // column centres
      function modes (ap) {
        if (!ap) return
        var y = 14
        if (!(ap.engaged || ap.pending)) { text('AP OFF', CX, y, 13, C.dim); return }
        var vert = ap.vert === 'ALT' ? 'ALT ' + Math.round(ap.alt * FT)
          : ap.vert === 'VS' ? 'VS ' + (ap.vs > 0 ? '+' : '') + Math.round(ap.vs * FPM)
          : ap.vert === 'PIT' ? 'PIT' : ''
        text('AP', MODE_COLS[0], y, 13, ap.pending ? C.inactive : C.mode)
        text(ap.lat === 'HDG' ? 'HDG ' + pad3(ap.hdg) : 'ROL', MODE_COLS[1], y, 13, C.mode)
        if (vert) text(vert, MODE_COLS[2], y, 13, C.mode)
      }

      // speed warnings, in their own spot at the top of the speed tape
      function speedFlags (ap) {
        if (!(ap && ap.lowSpeed)) return
        var w = SPD.w + 4, x = SPD.x - 4, y = SPD.y + 4
        ctx.fillStyle = 'rgba(0,0,0,0.85)'; ctx.fillRect(x, y, w, 18)
        ctx.strokeStyle = C.inactive; ctx.lineWidth = 1.5; ctx.strokeRect(x, y, w, 18)
        text('LOW SPD', x + w / 2, y + 9, 11, C.inactive)
      }

      function status (s) {
        var x = 6, y = H - 12
        ctx.font = '12px sans-serif'; ctx.textBaseline = 'middle'; ctx.textAlign = 'left'
        arr(s.sources).forEach(function (src) {
          ctx.fillStyle = C[src.state] || C.dim
          ctx.beginPath(); ctx.arc(x + 5, y, 5, 0, 2 * Math.PI); ctx.fill()
          var str = src.name + (src.state !== 'ok' && src.reason ? ': ' + src.reason : '')
          ctx.fillStyle = C.text; ctx.fillText(str, x + 14, y)
          x += 14 + ctx.measureText(str).width + 14
        })
        ctx.fillStyle = 'rgba(238,241,244,0.3)'; ctx.textAlign = 'right'
        ctx.fillText(BUILD + (s.luaLoadedAt ? ' · lua ' + s.luaLoadedAt : ''), W - 4, y)
      }

      function draw () {
        fit()
        ctx.clearRect(-W, -H, 3 * W, 3 * H)
        ctx.fillStyle = 'rgba(10,12,16,0.55)'; ctx.fillRect(0, 0, W, H)
        if (!state) {
          text('Waiting for beamngFlight_core…', W / 2, H / 2, 16, C.dim)
          return
        }
        var f = state.fields || {}, from = state.from || {}
        var ap = state.ap
        attitude(f); speed(f); speedFlags(ap); altitude(f, from, ap); vsi(f, ap); heading(f, from, ap); dtoLine(state.dto); corners(f); modes(ap); status(state)
        if (state.plane === false || state.plane === undefined || state.plane === null) {
          ctx.fillStyle = 'rgba(10,12,16,0.7)'; ctx.fillRect(0, 0, W, H - 26)
          text(state.plane === false ? 'Not a plane (no airplaneSurfaces)' : (state.vehId ? 'Checking the vehicle…' : 'No vehicle'),
            W / 2, H / 2 - 10, 18, C.text)
        }
      }

      // ---- autopilot panel ----------------------------------------------------------------------------
      scope.s = {}

      scope.sign = { hdgBug: 1, altBug: 1, vsBug: 1 }   // the +/- toggles
      scope.flip = function (k) { scope.sign[k] = -scope.sign[k] }
      // Scroll wheel on a bug's pill steps it, up = more, along the pill's ladder (data-ladder, smallest step first):
      // FAST_RUN notches in a row, each within SLOW_MS of the last, climb one rung; a notch after a gap of SLOW_MS or
      // more steps one rung down first, and after RESET_MS it starts at the bottom again. Shift: the top rung.
      // Swallowed, so the game camera doesn't zoom too. Deltas add up, so a touchpad's small ones step once per
      // notch's worth (100 px).
      var SLOW_MS = SETTINGS.wheelSlowMs, RESET_MS = SETTINGS.wheelResetMs, FAST_RUN = SETTINGS.wheelFastRun
      var wheel = {}   // per bug: { sum, rung, run, last }
      element[0].addEventListener('wheel', function (e) {
        var pill = e.target.closest ? e.target.closest('[data-bug]') : null
        if (!pill) return
        e.preventDefault(); e.stopPropagation()
        var bug = pill.getAttribute('data-bug')
        var ladder = pill.getAttribute('data-ladder').split(',').map(Number)
        var w = wheel[bug] || (wheel[bug] = { sum: 0, rung: 0, run: 0, last: 0 })
        var delta = e.deltaY || e.deltaX   // (Shift+wheel scrolls sideways in Chromium)
        w.sum += e.deltaMode === 1 ? delta * 40 : delta
        while (Math.abs(w.sum) >= 100) {
          var dir = w.sum < 0 ? 1 : -1
          w.sum += dir * 100
          var now = Date.now(), gap = now - w.last
          w.last = now
          if (gap >= RESET_MS) { w.rung = 0; w.run = 0 }
          else if (gap >= SLOW_MS) { w.rung = Math.max(0, w.rung - 1); w.run = 0 }
          else if (++w.run >= FAST_RUN && w.rung < ladder.length - 1) { w.rung++; w.run = 0 }
          scope.ap(bug, dir * (e.shiftKey ? ladder[ladder.length - 1] : ladder[w.rung]))
        }
      }, { passive: false })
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
        return (v > 0 ? '+' : '') + v + ' fpm'
      }


      // ---- airports panel ------------------------------------------------------------------------------
      scope.apt = { airports: [], code: '' }
      scope.dto = null
      scope.airport = function (cmd, arg) {
        bngApi.engineLua('if beamngFlight_core then beamngFlight_core.airport(' + JSON.stringify(cmd) +
          (arg !== undefined ? ', ' + JSON.stringify(arg) : '') + ') end')
      }
      scope.go = function () {
        var code = String(scope.apt.code || '').trim()
        if (code) scope.airport('dto', code)
      }
      scope.showAll = function () { scope.airport('showAll', !scope.apt.showAll) }
      scope.nmText = function (m) { return nm(m) + ' nm' }
      scope.brgText = function (b) { return num(b) ? pad3(b) + '°' : '---' }
      scope.etaText = eta
      scope.$on('BeamNGFlightAirports', function (event, data) {
        scope.$evalAsync(function () {
          var code = scope.apt.code, msg = scope.apt.msg, msgAt = scope.apt.msgAt
          scope.apt = data || {}
          scope.apt.airports = arr(scope.apt.airports)
          scope.apt.code = code
          if (scope.apt.msg) scope.apt.msgAt = Date.now()   // (a message stays up a few seconds)
          else if (msg && Date.now() - msgAt < SETTINGS.messageMs) { scope.apt.msg = msg; scope.apt.msgAt = msgAt }
        })
      })

      var logged = false
      scope.$on('BeamNGFlightState', function (event, data) {
        state = data
        if (data) scope.$evalAsync(function () { scope.s = data.ap || {}; scope.dto = data.dto || null })
        if (!logged) { logged = true; console.log('beamngFlight ' + BUILD + ': first state') }
        draw()
      })

      function hello (on) { bngApi.engineLua('if beamngFlight_core then beamngFlight_core.hello(' + on + ') end') }
      hello(true)
      var again = setInterval(function () { hello(true) }, 2000)   // (a GE Lua reload forgets the panel)
      draw()
      scope.$on('$destroy', function () { clearInterval(again); hello(false) })
    }
  }
}]);
