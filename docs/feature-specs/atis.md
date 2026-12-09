# ATIS (#61)

The first radio function: an airport's recorded information broadcast (ATIS: automatic terminal information
service), spoken by a synthetic voice that sounds like the automated US broadcasts of today (KLAX, KLGA, KJFK).
Sources: `docs/references/radios.md`, `docs/references/navigation.md` (magnetic variation). Status: built
2026-12-09 (`atis.lua`, `magvar.lua`); heard in game at KORD with a real METAR. Voice quality on real messages: #108.

## Decided

- **Voice: live synthesis in game**, not pre-recorded clips (dark, 2026-12-08): any text can be spoken (airport
  names, later real METAR remarks, NOTAMs, ATC). Clips made offline with the same settings stay the fallback.
- **Sound** (tuned by ear and by measurement against a LAX recording, dark: "very close... good enough to roll
  with"):
  - espeak-ng, klatt 2 mode, voice variant `dev/voice/atis1` (pitch 72-118 Hz; formants 1-3 at 85-86% with F1/F2
    strengthened, the top weakened), rate 150 words a minute, as measured from the LAX recording (dark, 2026-12-09: tried 180, back to 150, said to be
    the FAA's recommended upper limit: source to find for docs/references/radios.md; the ASOS guide has 100). Heard
    with our own Klatt (#95): "perfect as is".
  - One synthesizer call per ATIS item, ending in a full stop: the voice starts low, rises and falls at the end of
    each item, as the real one does. 600 ms of silence between items (dark, 2026-12-09, by ear in game; first set to
    750: measured 0.9-1.2 s to -30 dB, heard as
    ~750 ms).
  - Tone: EQ to `dev/voice/target_ltas.tsv` (about +18 dB at 300-400 Hz and +9 at 500 relative to 1 kHz, -7 at
    2 kHz, -16 at 2.5 kHz).
  - Radio path: band 280-2700 Hz with a steep top (3 two-pole low-passes), compressor between threshold -20 dB /
    ratio 4 (a bit loose) and -26 dB / ratio 8 plus a limiter (dark: "a smidge over squashed"): try ~-23 dB, ratio
    6, attack 3 ms, release 150 ms, knee 6 dB; faint white hiss in the band. Measured target: speech level spread
    ~13 dB (10-90%), peak-to-average ~10.3 dB.
  - Level (dark, 2026-12-09: loud and clear at the source, tuned later): normalise the finished voice to about
    -16 LUFS integrated, true peak at most -1 dBTP (peaks then land around -6 to -3 dBFS with this compression).
    The samples were -26 to -27 LUFS (too quiet); the LAX recording -21 LUFS. Volume is then the radio's job.
  - The voice's tone belongs to the voice; band, compression, hiss and volume belong to the radio (later: signal
    strength and distance change them).
- **Playback: Web Audio in the UI** (dark, 2026-12-08): heard in game, but outside the game's mixer (it ignores
  master volume and plays while paused; docs/QUIRKS.md). So the radio follows the game itself: volume = master ×
  Intercom (the game's co-driver voice slider, the nearest thing to a headset) × our own trim in dB (default 0, for
  players who keep pacenotes at a level they like), and the radio goes quiet while the game is paused.
- **Message format**: follow the ASOS/AWOS voice rules (docs/references/radios.md): location, "information"
  letter, zulu time, then each element with its spoken label ("wind three five zero at six", "visibility one zero",
  "temperature one six, dew point zero one", "altimeter three zero two niner"), missing elements said as "missing",
  wind in magnetic degrees rounded to 10, digits one by one, "niner"; ends "advise on initial contact you have
  information <letter>". Remarks (RMK) aren't read. Text normalisation (abbreviations to words): the worked KLAX example
  on #61.
- **Data**: the airport's real METAR, through our companion add-on (#107, `metar.lua`). BeamNG.Earth's own weather
  is at the player only, so it was dropped (2026-12-09).
- **Built as** (dark's choices, 2026-12-09; how in `atis.lua`'s header):
  - Wind spoken in **magnetic** from the METAR's true, through the World Magnetic Model 2025 (`magvar.lua`).
  - **US wording everywhere**; the altimeter in inches where the report has `A2992`, else "Q N H one zero one three"
    from `Q1013`. ICAO wording elsewhere (metres, CAVOK, ...) is a `LATER:` for when we fly outside the US.
  - **No report** (no METAR for the airport, or no companion): "<airport> weather not available." on the loop.
  - **Runway in use** (ATIS only): the runway end most into the wind and its parallels, "Landing and departing
    runways two two right and two two left."; the longest runway under 5 kt or a variable wind. Real airports choose
    their own (noise, calm-wind runways) and nothing in our data says which: `LATER:` D-ATIS text where it exists.
  - AWOS / ASOS: "<airport> automated weather observation.", the weather items, no letter, runway or closing. An
    airport listing ATIS and ASOS on one frequency is one station, the ATIS.
  - The information letter steps on with each new report; a station's first letter comes from its report's hour.
  - 0.6 s between items, 3 s after the last before the message starts again (dark, 2026-12-09).
  - A new report makes a new message; the UI starts it at once where the broadcast is (`LATER:` at the end of the
    round).

## Open (decide before building)

1. ~~Synthesizer in game~~ (#95, decided and built 2026-12-09): our own Klatt synthesizer in game Lua
   (`klatt.lua`, atis1's formant scale and strengths), front end `speechtext.lua`: pronunciations and per-word timing
   from a table made at build time by espeak-ng (`tools/build_speech.py`: the vocabulary in `tools/speech_words.txt`
   and every word of the names of airports with a weather frequency; espeak-ng isn't shipped), phrase-end lengthening
   and comma pauses measured from espeak, the tune by rule. A name with a word not in the table: say the ICAO code
   instead (dark, 2026-12-09). Rendered in Lua, played by the UI (`speech.lua`, `radio.js`).
2. **The radio around it**: docs/feature-specs/radio.md (draft): ATIS is a looping text station heard on COM 1,
   its first slice.
3. ~~Altimeter without pressure data~~: moot, METARs carry it (2026-12-09).
