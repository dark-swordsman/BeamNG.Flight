# Klatt prototype (#95)

Development only. A first formant synthesizer of our own, to hear whether it can replace espeak-ng in game
(espeak-ng compiled to JS is too slow in the UI: docs/QUIRKS.md, 2026-12-09). dark, 2026-12-09: with timing and pitch
from `atis1` (not the default voice), "perfect as is" (at 150 words a minute; 180 tried and dropped). The real one goes into game Lua (LuaJIT is ~9 times faster than the UI's JS).

- `klatt.mjs`: the synthesizer (Node). Klatt-style: a glottal pulse with a spectral tilt through cascade resonators
  F1-F5 and a nasal pole/zero for voiced sounds; noise through parallel resonators (peak-normalized) for
  frication and bursts; first difference for lip radiation. Phoneme targets are textbook adult-male formants
  (Klatt 1980 / Peterson-Barney style), interpolated between key points (coarticulation); the `atis1` formant
  scale (F1/F2 85%, F3 86%, F4 95%, F5 105%). Not yet: atis1's formant strengths (F1 160%, F2 130%, ...).
- Timing and pitch still come from espeak-ng: `pho.c` prints its phoneme events (name, start sample) with the
  `en-us+atis1` voice and writes espeak's audio; `run.py` tracks the pitch of that audio (autocorrelation, 10 ms) and
  feeds both to `klatt.mjs`. In game, timing and pitch need rules of our own, and pronunciations made at build time.
- `run.py ESPEAK_NATIVE_BUILD [RATE]` (words a minute, default 150: the spec's rate): renders `items.txt` (a LAX-style ATIS, one item a line) both ways into
  `dev/voice/samples/klatt/`: `klatt_*` and `espeak_*`, `_dry` and `_radio` (the game's radio chain offline: clip
  at -16 LUFS, band 280-2700 Hz as radio.js, compressor -23 dB / 6:1, faint hiss).

Setup: a native espeak-ng 1.52.0 build (static libraries), in a short path (its data compiler cuts long paths):

    git clone --depth 1 --branch 1.52.0 https://github.com/espeak-ng/espeak-ng.git /tmp/espeak-flight/src
    cmake -S /tmp/espeak-flight/src -B /tmp/espeak-flight/native -DCMAKE_BUILD_TYPE=Release \
      -DUSE_MBROLA=OFF -DUSE_LIBSONIC=OFF -DUSE_LIBPCAUDIO=OFF -DUSE_ASYNC=OFF
    cmake --build /tmp/espeak-flight/native -j
    mkdir -p dev/voice/samples/klatt
    bash -c 'L=$(find /tmp/espeak-flight/native/src -name "*.a"); c++ -O2 -x c dev/voice/klatt/pho.c -x none \
      -I/tmp/espeak-flight/src/src/include $L $L -lm -o dev/voice/samples/klatt/pho'
    python3 dev/voice/klatt/run.py /tmp/espeak-flight/native

(espeak-ng is GPL-3; `pho.c` links it and is a development tool only, never shipped.)

The game's port: `lua/ge/extensions/beamngFlight/klatt.lua` (the same synthesizer as a render job that can stop and
go on each frame). `python3 dev/voice/klatt/compare.py` (after run.py) renders the items with both, checks them sample
for sample (2026-12-09: identical or 1 step of 16 bits apart; 1 ms slices identical to one go) and prints the Lua
cost (~3 ms of luajit per second of speech); `lua_dry.wav` is the Lua render to listen to. Keep the two in step
until the prototype is retired. `say.lua` says sentences with the game's whole engine (front end `speechtext.lua` + `klatt.lua`) under
luajit: `luajit dev/voice/klatt/say.lua . out.raw "Wind two five zero at one one."` (needs `tools/build_speech.py`
run once).
