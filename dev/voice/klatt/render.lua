-- Renders one input with the game's synthesizer (lua/ge/extensions/beamngFlight/klatt.lua) under plain luajit, for
-- compare.py.  luajit render.lua REPO in.lua out.raw [slice_s]
-- in.lua returns the input table (compare.py writes it from the prototype's JSON). slice_s: render in steps of that
-- many seconds (the game's way) instead of at once. Prints the render's CPU time and the number of steps.
local repo, inFile, outFile, slice = arg[1], arg[2], arg[3], tonumber(arg[4])
package.path = repo .. '/lua/ge/extensions/?.lua;' .. package.path
local ffi = require('ffi')
local klatt = require('beamngFlight/klatt')
local input = dofile(inFile)
local job = assert(klatt.new(input, { log = function(l, t) io.stderr:write(l, ' ', t, '\n') end }))
local t0, steps = os.clock(), 0
repeat steps = steps + 1 until job:step(slice or 1e9) or steps > 1e6
local cpu = os.clock() - t0
assert(job.done, 'not done after ' .. steps .. ' steps')
local f = assert(io.open(outFile, 'wb'))
f:write(ffi.string(job.pcm, job.n * 2))
f:close()
print(string.format('%.4f %d', cpu, steps))
