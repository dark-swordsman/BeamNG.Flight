-- beamngFlightDev_bench (development only, never released; #48): how much data can move between a companion
-- program, game Lua and the UI, and what it costs the frame. Decides how the radio's audio travels (voice from
-- outside the game -> Lua -> UI Web Audio, and the mic the other way). Results go to beamng.log (tag
-- beamngFlightDev) and M.results; nothing here runs until asked.
--
--   M.companion(budgetMs)  with dev/companion_probe/bnf_probe.py listening on 127.0.0.1:51920: its report, 20 round
--                          trips, 5 s of companion -> Lua at full speed, then 3 s of Lua -> companion. Lua reads and
--                          writes at most budgetMs of each frame (default 2), the way the radio would.
--   M.ui()                 Lua -> UI per frame in growing sizes, by guihooks.trigger and by be:executeJS (2 s each),
--                          then UI -> Lua by bngApi.engineLua (2 s each). Base64 both ways, decoded on arrival,
--                          as audio would be.
--   M.stop()               ends whatever runs.
--
--   python3 dev/remote.py lua 'beamngFlightDev_bench.companion()'
--   python3 dev/remote.py lua 'return dumps(beamngFlightDev_bench.results)'

local M = {}
M.results = {}

local PORT = 51920
local CHUNK = 65536
local MAX_PASSES = 4096            -- socket reads / writes per frame, whatever the budget
local UI_SIZES = { 1024, 4096, 16384, 65536, 262144, 1048576 }   -- raw bytes per frame (audio: 8 kHz 16-bit = 16000/s)
local STEP_S = 2

local socket = require('socket')
local mime = require('mime')
local now = socket.gettime

local function out(level, msg) log(level, 'beamngFlightDev', 'bench: ' .. msg) end

local job = nil   -- the running benchmark: { name, step(dt) } ; nil when idle

-- frame time while a step runs, against the idle baseline
-- plus the engine's own CPU time and GPU wait for the frame (what the game's telemetry reads, $fps::*)
local function newFrames() return { n = 0, sum = 0, max = 0, cpu = 0, cpuMax = 0, wait = 0 } end
local function addFrame(f, dt)
  f.n = f.n + 1; f.sum = f.sum + dt; if dt > f.max then f.max = dt end
  local cpu = tonumber(getConsoleVariable('$fps::cpuTime')) or 0
  f.cpu = f.cpu + cpu; if cpu > f.cpuMax then f.cpuMax = cpu end
  f.wait = f.wait + (tonumber(getConsoleVariable('$fps::waitForGPU')) or 0)
end
local function frameText(f)
  if f.n == 0 then return 'no frames' end
  return string.format('frame avg %.1f ms, max %.1f ms; CPU avg %.2f ms, max %.2f ms; GPU wait %.2f ms (%d frames)',
    f.sum / f.n * 1000, f.max * 1000, f.cpu / f.n, f.cpuMax, f.wait / f.n, f.n)
end

-- ---- companion <-> Lua ---------------------------------------------------------------------------------------

function M.companion(budgetMs)
  budgetMs = budgetMs or 2
  local c = socket.tcp()
  c:settimeout(1)
  local ok, err = c:connect('127.0.0.1', PORT)
  if not ok then out('E', 'companion: connect failed: ' .. tostring(err)); c:close(); return 'connect failed: ' .. tostring(err) end
  c:setoption('tcp-nodelay', true)
  c:settimeout(0)
  local r = { budgetMs = budgetMs, game = beamng_versiond }
  M.results.companion = r
  local buf = ''
  local phase, t0, pings, pingAt, frames = 'info', now(), 0, nil, newFrames()
  local down = { bytes = 0, first = nil, last = nil, ms = 0 }
  local up = { bytes = 0, ms = 0, pieces = 0, waiting = false, data = string.rep('x', CHUNK) }
  local PIECE = 4 * 1024 * 1024
  c:send('info\n')

  -- read whatever is there within the budget; returns the bytes read (appended to buf unless raw)
  local function pull(raw)
    local start, got = now(), 0
    for _ = 1, MAX_PASSES do
      local d, e, part = c:receive(CHUNK)
      d = d or part
      if d and #d > 0 then
        got = got + #d
        if not raw then buf = buf .. d end
      end
      if e == 'closed' then phase = 'closed'; break end
      if not d or #d < CHUNK or (now() - start) * 1000 > budgetMs then break end
    end
    return got, (now() - start) * 1000
  end
  local function line()
    local i = buf:find('\n', 1, true)
    if not i then return nil end
    local l = buf:sub(1, i - 1); buf = buf:sub(i + 1)
    return l
  end

  job = { name = 'companion', step = function(dt)
    addFrame(frames, dt)
    if phase == 'info' then
      pull(false)
      local l = line()
      if l then r.info = jsonDecode(l); phase = 'ping'; pingAt = nil end
    elseif phase == 'ping' then
      if not pingAt then pingAt = { t = now(), frames = 0 }; c:send('ping ' .. pings .. '\n') end
      pingAt.frames = pingAt.frames + 1
      pull(false)
      local l = line()
      if l then
        r.rttMs = (r.rttMs or 0) + (now() - pingAt.t) * 1000
        r.rttFrames = (r.rttFrames or 0) + pingAt.frames
        pings = pings + 1; pingAt = nil
        if pings >= 20 then
          r.rttMs = r.rttMs / pings; r.rttFrames = r.rttFrames / pings
          phase = 'down'; frames = newFrames(); c:send('down 5\n'); t0 = now()
        end
      end
    elseif phase == 'down' then
      local got, ms = pull(true)
      if got > 0 then
        down.bytes = down.bytes + got; down.ms = down.ms + ms
        down.first = down.first or now(); down.last = now()
      end
      -- the companion stops after 5 s; 1 s of silence after that ends the phase
      if now() - t0 > 30 or (down.last and now() - down.last > 1) then
        local secs = (down.last or now()) - (down.first or now())
        r.down = { bytes = down.bytes, secs = secs, mbPerS = down.bytes / math.max(secs, 1e-3) / 1e6,
          luaMsPerFrame = down.ms / math.max(frames.n, 1), frames = frameText(frames) }
        out('I', string.format('companion -> Lua: %.1f MB/s (%.1f MB in %.1f s), Lua %.2f ms/frame, %s',
          r.down.mbPerS, down.bytes / 1e6, secs, r.down.luaMsPerFrame, r.down.frames))
        phase = 'up'; frames = newFrames(); t0 = now()
      end
    elseif phase == 'up' then
      -- 4 MB pieces, each announced and answered, for 3 s; written within the budget each frame
      local start = now()
      if not up.waiting then
        if now() - t0 > 3 then
          local secs = now() - t0
          r.up = { bytes = up.bytes, secs = secs, mbPerS = up.bytes / secs / 1e6,
            luaMsPerFrame = up.ms / math.max(frames.n, 1), frames = frameText(frames) }
          out('I', string.format('Lua -> companion: %.1f MB/s (%.1f MB in %.1f s), Lua %.2f ms/frame, %s',
            r.up.mbPerS, up.bytes / 1e6, secs, r.up.luaMsPerFrame, r.up.frames))
          c:send('bye\n'); c:close(); job = nil
          out('I', 'companion: done, round trip ' .. string.format('%.2f ms / %.1f frames', r.rttMs, r.rttFrames))
          return
        end
        c:send('up ' .. PIECE .. '\n'); up.left = PIECE; up.waiting = true
      end
      for _ = 1, MAX_PASSES do
        if up.left <= 0 or (now() - start) * 1000 > budgetMs then break end
        local piece = up.left >= CHUNK and up.data or up.data:sub(1, up.left)
        local last, e, partial = c:send(piece)
        local n = last or partial or 0
        up.left = up.left - n; up.bytes = up.bytes + n
        if e == 'closed' then phase = 'closed'; break end
        if n < #piece then break end
      end
      up.ms = up.ms + (now() - start) * 1000
      if up.left <= 0 then
        pull(false)
        if line() then up.waiting = false; up.pieces = up.pieces + 1 end
      end
    end
    if phase == 'closed' then out('E', 'companion: connection closed in the middle'); c:close(); job = nil end
  end }
  return 'running (results in the log and beamngFlightDev_bench.results.companion)'
end

-- ---- Lua <-> UI ---------------------------------------------------------------------------------------------

-- The UI side, put in place by executeJS: counts and decodes what arrives, answers report requests.
local UI_JS = [=[
(function(){
  var owner = window.__bngStreamHooksOwner;
  var st = window.__bfBench = {bytes: 0, n: 0, ms: 0, miss: 0, last: -1};
  function take(seq, b64) {
    var t = performance.now();
    var raw = atob(b64);
    st.bytes += raw.length; st.n++;
    if (st.last >= 0 && seq !== st.last + 1) st.miss++;
    st.last = seq;
    st.ms += performance.now() - t;
  }
  window.__bfBenchJS = take;
  if (owner) owner.hookAdd('bfBench', function(name, args){
    if (name !== 'BeamNGFlightDevBench') return;
    var d = Array.isArray(args) ? args[0] : args;
    take(d.s, d.b);
  }, 'hook');
  window.__bfBenchReport = function(){
    bngApi.engineLua('beamngFlightDev_bench.uiReport(' + st.bytes + ',' + st.n + ',' + st.ms.toFixed(3) + ',' + st.miss + ')');
    st.bytes = 0; st.n = 0; st.ms = 0; st.miss = 0; st.last = -1;
  };
  // UI -> Lua: each animation frame, one engineLua call carrying `size` bytes as base64, STEP ms per size
  window.__bfBenchUp = function(sizes, stepMs){
    var i = -1, payload = null, until = 0;
    function next(){
      i++;
      if (i >= sizes.length) { bngApi.engineLua('beamngFlightDev_bench.upDone()'); return; }
      var s = ''; for (var k = 0; k < sizes[i]; k++) s += String.fromCharCode(k & 255);
      payload = btoa(s);
      bngApi.engineLua('beamngFlightDev_bench.upStep(' + sizes[i] + ')');
      until = performance.now() + stepMs;
      requestAnimationFrame(tick);
    }
    function tick(){
      if (performance.now() >= until) { setTimeout(next, 500); return; }
      bngApi.engineLua("beamngFlightDev_bench.up('" + payload + "')");
      requestAnimationFrame(tick);
    }
    next();
  };
  bngApi.engineLua('beamngFlightDev_bench.uiReady(' + (owner ? 'true' : 'false') + ')');
})();
]=]

local uiReport = nil
function M.uiReady(hasOwner) if job and job.name == 'ui' then job.ready = true; job.hasOwner = hasOwner end end
function M.uiReport(bytes, n, ms, miss) uiReport = { bytes = bytes, n = n, ms = ms, miss = miss } end

local upState = nil
function M.upStep(size)
  if upState and upState.cur then table.insert(upState.done, upState.cur) end
  if upState then upState.cur = { size = size, bytes = 0, n = 0, ms = 0, t0 = now(), frames = newFrames() } end
end
function M.up(b64)
  if not (upState and upState.cur) then return end
  local t = now()
  local raw = mime.unb64(b64)
  local cur = upState.cur
  cur.bytes = cur.bytes + #(raw or ''); cur.n = cur.n + 1; cur.ms = cur.ms + (now() - t) * 1000
end
function M.upDone() if upState then M.upStep(nil); upState.finished = true end end

function M.ui()
  local r = { down = {}, up = {} }
  M.results.ui = r
  local steps = { { method = 'idle' } }
  for _, m in ipairs({ 'hook', 'js' }) do
    for _, s in ipairs(UI_SIZES) do table.insert(steps, { method = m, size = s }) end
  end
  local i, t0, stage, frames, seq, luaMs, payload = 1, nil, 'wait', newFrames(), 0, 0, nil
  be:executeJS(UI_JS)
  job = { name = 'ui', step = function(dt)
    local st = steps[i]
    if stage == 'wait' then
      if not job.ready then return end
      if not job.hasOwner then out('E', 'ui: no window.__bngStreamHooksOwner: hook step will count nothing') end
      stage = 'run'; t0 = now(); frames = newFrames(); luaMs = 0; seq = 0
      if st.size then
        local s = {}
        for k = 1, st.size do s[k] = string.char((k * 7) % 256) end
        payload = table.concat(s)
      end
    elseif stage == 'run' then
      addFrame(frames, dt)
      if st.size then
        local t = now()
        local b64 = mime.b64(payload)
        if st.method == 'hook' then guihooks.trigger('BeamNGFlightDevBench', { s = seq, b = b64 })
        else be:executeJS('__bfBenchJS(' .. seq .. ",'" .. b64 .. "')") end
        luaMs = luaMs + (now() - t) * 1000
        seq = seq + 1
      end
      if now() - t0 >= STEP_S then stage = 'drain'; t0 = now() end
    elseif stage == 'drain' then
      if now() - t0 > 0.5 and not uiReport and not job.asked then job.asked = true; be:executeJS('__bfBenchReport()') end
      if uiReport then
        local res = { method = st.method, size = st.size, sent = seq, got = uiReport.n, missed = uiReport.miss,
          mbPerS = uiReport.bytes / STEP_S / 1e6, luaMsPerFrame = luaMs / math.max(frames.n, 1),
          uiMsPerMsg = uiReport.ms / math.max(uiReport.n, 1), frames = frameText(frames) }
        table.insert(r.down, res)
        out('I', string.format('Lua -> UI %-4s %7s B/frame: %.2f MB/s received, %d/%d messages (%d out of order), Lua %.2f ms/frame, UI %.2f ms/message, %s',
          st.method, tostring(st.size or 0), res.mbPerS, res.got, res.sent, res.missed, res.luaMsPerFrame, res.uiMsPerMsg, res.frames))
        uiReport = nil; job.asked = false
        i = i + 1
        if i > #steps then
          stage = 'up'
          upState = { done = {} }
          be:executeJS('__bfBenchUp(' .. jsonEncode(UI_SIZES) .. ',' .. STEP_S * 1000 .. ')')
        else stage = 'wait' end
      elseif now() - t0 > 10 then out('E', 'ui: no report from the UI'); job = nil end
    elseif stage == 'up' then
      if upState.cur then addFrame(upState.cur.frames, dt) end
      if upState.finished then
        for _, c in ipairs(upState.done) do
          local secs = STEP_S
          local res = { size = c.size, got = c.n, mbPerS = c.bytes / secs / 1e6, luaMsPerMsg = c.ms / math.max(c.n, 1),
            frames = frameText(c.frames) }
          table.insert(r.up, res)
          out('I', string.format('UI -> Lua %7d B/message: %.2f MB/s, %d messages, Lua decode %.3f ms/message, %s',
            c.size, res.mbPerS, res.got, res.luaMsPerMsg, res.frames))
        end
        upState = nil; job = nil
        out('I', 'ui: done')
      end
    end
  end }
  return 'running (about 40 s; results in the log and beamngFlightDev_bench.results.ui)'
end

function M.stop() job = nil; upState = nil; return 'stopped' end

function M.onUpdate(dtReal)
  if not job then return end
  local ok, err = pcall(job.step, dtReal)
  if not ok then out('E', job.name .. ' failed: ' .. tostring(err)); job = nil end
end

return M
