-- The speech engine's front end (#95): turns a sentence of plain words into what the synthesizer (klatt.lua) says:
-- phonemes with their start and end, and a pitch track. Numbers and abbreviations must already be words ("two five
-- zero", not "250"): writing out a message is its maker's job (ATIS, #61).
--
-- How it works, in plain words:
-- - Words: each word's phonemes and how long each lasts come from a table made at build time by espeak-ng
--   (data/pronounce.lua, tools/build_speech.py): espeak said every word inside a sentence, so the timing is that of
--   a word in the middle of a phrase. A word not in the table can't be said: compose() returns the missing words,
--   and the message's maker says something else (an airport's ICAO code in place of its name, for now).
-- - Phrases: commas and full stops split a sentence into phrases. The end of each phrase is drawn out (from its last
--   vowel on, by finalStretch, measured from espeak); a comma adds a pause (commaPause, also measured).
-- - Pitch: the ATIS voice's tune, measured from espeak-ng's atis1 renders of the test items (2026-12-09): within a
--   phrase the first stressed syllable is high (~118 Hz) and each following one a step lower; a phrase before a comma
--   rises a little at its end (~103 Hz, "more to come"); a sentence falls to the voice's bottom (~72 Hz) at its end.
--   Between those points the pitch slides straight.
--
-- LATER: our own timing rules (a base length per phoneme, longer when stressed or before a voiced consonant, ...: the
-- MITalk duration rules) instead of espeak's per-word timing: any word the same way, no table timing to keep, but a
-- rhythm to tune by ear again (dark, 2026-12-09: espeak's timing first, this as an option).

local M = {}

-- the tune and timing settings (Hz, s): measured from espeak-ng's atis1 renders, tuned by ear later
local PROSODY = {
  top = 118,         -- the first stressed syllable of a phrase
  step = 7,          -- each further stressed syllable this much lower
  floor = 88,        -- but not below this
  start = 92,        -- the very start of a sentence (before its first stress)
  commaRise = 103,   -- the end of a phrase before a comma
  bottom = 72,       -- the end of a sentence
  leadS = 0.05,      -- silence before the sentence
  tailS = 0.1,       -- and after it (the gap between items is the message's, not this)
  stopPause = 2,     -- a full stop inside the text pauses this many commas' worth
}
local FRAME_S = 0.01   -- the pitch track's step (klatt.lua reads it every 10 ms)
local MAX_WORDS = 200  -- a sentence longer than this is refused (bounds the work)

local tableData, tableErr = nil, nil

local function pronounce()
  if tableData or tableErr then return tableData, tableErr end
  local ok, t = pcall(require, 'beamngFlight/data/pronounce')
  if not ok or type(t) ~= 'table' or type(t.words) ~= 'table' then
    tableErr = 'data/pronounce.lua missing or broken (run tools/build_speech.py): ' .. tostring(not ok and t or 'no words')
  else
    tableData = t
  end
  return tableData, tableErr
end

local cache = {}   -- word -> { { ph, dur }, ... } (parsed from the table's strings once)
local function phonemesOf(t, w)
  local c = cache[w]
  if c then return c end
  local s = t.words[w]
  if not s then return nil end
  c = {}
  for ph, d in s:gmatch('(%S+) (%d+)') do c[#c + 1] = { ph, tonumber(d) } end
  cache[w] = c
  return c
end

local VOWEL_FREE = { p = 1, b = 1, t = 1, d = 1, k = 1, g = 1, f = 1, v = 1, T = 1, D = 1, s = 1, z = 1, S = 1, Z = 1,
  h = 1, m = 1, n = 1, N = 1, l = 1, r = 1, w = 1, j = 1, tS = 1, dZ = 1, ['t#'] = 1, ['?'] = 1, ['r-'] = 1, ['l#'] = 1,
  ['n-'] = 1, t2 = 1, x = 1 }
local function isVowel(ph) return not VOWEL_FREE[ph:gsub("^[',]", '')] and ph:sub(1, 1) ~= '_' end

-- Can every word of text be said? true, or false and the list of words that can't.
function M.canSay(text)
  local t, err = pronounce()
  if not t then return false, { err } end
  local missing = {}
  for w in tostring(text):lower():gmatch("[a-z']+") do
    if not t.words[w] then missing[#missing + 1] = w end
  end
  return #missing == 0, missing
end

-- The synthesizer's input for text ({ total, segs, f0, text }), or nil and why (a list of missing words, or an
-- error). rate: words a minute (default the table's, 150).
function M.compose(text, rate)
  local t, err = pronounce()
  if not t then return nil, err end
  text = tostring(text or '')
  local fs = t.fs
  local speed = (t.rate or 150) / (tonumber(rate) or t.rate or 150)   -- (durations scale by this)

  -- tokens: words, and the punctuation that splits phrases
  local tokens, missing, nWords = {}, {}, 0
  for word, punct in text:lower():gsub('’', "'"):gmatch("([a-z']*)([^a-z']*)") do
    if word ~= '' then
      nWords = nWords + 1
      if nWords > MAX_WORDS then return nil, 'more than ' .. MAX_WORDS .. ' words' end
      local phs = phonemesOf(t, word)
      if phs then tokens[#tokens + 1] = { word = word, phs = phs } else missing[#missing + 1] = word end
    end
    if punct:find('[.!?]') then tokens[#tokens + 1] = { stop = true }
    elseif punct:find('[,;:]') then tokens[#tokens + 1] = { comma = true } end
  end
  if #missing > 0 then return nil, missing end
  if nWords == 0 then return nil, 'nothing to say' end

  -- phonemes in a row, phrase ends drawn out, pauses added; phrase boundaries kept for the tune
  local segs, pos = {}, 0
  local phrases, cur = {}, { first = 1 }   -- each: first / last seg index, how it ends ('comma' or 'stop')
  local function add(ph, n)
    n = math.max(1, math.floor(n + 0.5))
    segs[#segs + 1] = { ph = ph, start = pos, ['end'] = pos + n }
    pos = pos + n
  end
  local function endPhrase(how)
    if #segs < cur.first then return end   -- (nothing in it: two marks in a row)
    -- draw out the end: from the last vowel of the phrase on
    local from = cur.first
    for i = #segs, cur.first, -1 do if isVowel(segs[i].ph) then from = i; break end end
    local cursor = segs[from].start
    for i = from, #segs do
      local s = segs[i]
      local len = (s['end'] - s.start) * t.finalStretch
      s.start, s['end'] = cursor, cursor + len
      cursor = cursor + len
    end
    pos = cursor
    cur.last, cur.how = #segs, how
    phrases[#phrases + 1] = cur
    cur = { first = #segs + 1 }
  end
  add('_', PROSODY.leadS * fs)
  cur.first = 2
  for _, tok in ipairs(tokens) do
    if tok.phs then
      for _, p in ipairs(tok.phs) do add(p[1], p[2] * speed) end
    elseif tok.comma or tok.stop then
      endPhrase(tok.stop and 'stop' or 'comma')
      if #segs >= 1 and segs[#segs].ph ~= '_' then
        add('_', t.commaPause * speed * (tok.stop and PROSODY.stopPause or 1))
        cur.first = #segs + 1
      end
    end
  end
  endPhrase('stop')
  -- a sentence's last pause is the tail, not a comma's
  if segs[#segs].ph == '_' and #segs > 1 then pos = segs[#segs].start; segs[#segs] = nil end
  add('_', PROSODY.tailS * fs)
  -- whole samples, in order (the stretch made fractions)
  local at = 0
  for _, s in ipairs(segs) do
    local n = math.max(1, math.floor(s['end'] - s.start + 0.5))
    s.start, s['end'] = at, at + n
    at = at + n
  end
  local total = at

  -- the tune: points (time in samples, Hz), then a 10 ms track sliding between them
  local pts = { { 0, PROSODY.start } }
  for _, ph in ipairs(phrases) do
    local k = 0
    local lastVowelEnd = nil
    for i = ph.first, ph.last do
      local s = segs[i]
      if s.ph:sub(1, 1) == "'" then
        pts[#pts + 1] = { (s.start + s['end']) / 2, math.max(PROSODY.floor, PROSODY.top - PROSODY.step * k) }
        k = k + 1
      end
      if isVowel(s.ph) then lastVowelEnd = s['end'] end
    end
    if lastVowelEnd then
      pts[#pts + 1] = { lastVowelEnd, ph.how == 'comma' and PROSODY.commaRise or PROSODY.bottom }
    end
  end
  table.sort(pts, function(a, b) return a[1] < b[1] end)
  local hop = FRAME_S * fs
  local nf = math.floor(total / hop) + 2
  local f0, j = {}, 1
  for i = 0, nf - 1 do
    local x = i * hop
    while j < #pts and pts[j + 1][1] <= x do j = j + 1 end   -- (bounded: j only advances, up to #pts)
    local a, b = pts[j], pts[math.min(#pts, j + 1)]
    local v = a[2]
    if b[1] > a[1] and x > a[1] then v = a[2] + (b[2] - a[2]) * math.min(1, (x - a[1]) / (b[1] - a[1])) end
    f0[i + 1] = v
  end
  return { total = total, segs = segs, f0 = f0, text = text }
end

return M
