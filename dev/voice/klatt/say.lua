-- Says sentences with the game's speech engine (front end speechtext.lua + synthesizer klatt.lua) under plain luajit,
-- to listen to outside the game.  luajit say.lua REPO OUT.raw "sentence" ["sentence" ...]
-- Writes raw 16-bit mono at 22050 Hz, 0.6 s between sentences (as the radio's items), and prints per sentence its
-- length and render time. Needs data/pronounce.lua (tools/build_speech.py).
local repo, outFile = arg[1], arg[2]
package.path = repo .. '/lua/ge/extensions/?.lua;' .. package.path
-- Optional, from the environment: SAY_EXTRA, a Lua file returning { [word] = "ph dur ..." } merged into the table
-- (words the game's table lacks: dev/voice/claude_voice.py makes them with espeak-ng); SAY_RATE, words a minute.
local ffi = require('ffi')
local ok, table_ = pcall(require, 'beamngFlight/data/pronounce')
if not ok then   -- (no table built: extra words only, with the measured phrase values)
  table_ = { version = 1, fs = 22050, rate = 150, finalStretch = 1.353, commaPause = 5489, words = {} }
  package.loaded['beamngFlight/data/pronounce'] = table_
end
if os.getenv('SAY_EXTRA') then
  for w, s in pairs(dofile(os.getenv('SAY_EXTRA'))) do table_.words[w] = s end
end
local rate = tonumber(os.getenv('SAY_RATE'))
local klatt = require('beamngFlight/klatt')
local text = require('beamngFlight/speechtext')
local f = assert(io.open(outFile, 'wb'))
local gap = string.rep('\0\0', math.floor(0.6 * klatt.FS))
for i = 3, #arg do
  local input, why = text.compose(arg[i], rate)
  if not input then
    io.stderr:write('cannot say "', arg[i], '": ', type(why) == 'table' and table.concat(why, ' ') or tostring(why), '\n')
  else
    local job = assert(klatt.new(input, { log = function(l, m) io.stderr:write(l, ' ', m, '\n') end }))
    local t0 = os.clock()
    job:step(1e9)
    f:write(ffi.string(job.pcm, job.n * 2), gap)
    print(string.format('%.2f s (%.1f ms): %s', job.n / klatt.FS, (os.clock() - t0) * 1000, arg[i]))
  end
end
f:close()
