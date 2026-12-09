# ATIS voice: tuning tools (#61)

Development only (`dev/` doesn't ship). How the ATIS voice was tuned, so it can be made again or changed. The plan
and the settings in use are in `docs/feature-specs/atis.md`.

- `atis1`: espeak-ng voice variant. Use it from a copy of espeak-ng's data folder:
  `cp -r /usr/share/espeak-ng-data <dir>; cp atis1 "<dir>/voices/!v/"; espeak-ng --path=<dir> -v en-us+atis1 -s 150 "..."`.
  Speak one ATIS item per call, ending in a full stop (that gives the falling end), then 750 ms of silence.
- `target_ltas.tsv`: the tone to match, dB relative to 1 kHz by frequency. Measured from a recorded LAX automated
  ATIS (noise power subtracted). The recording itself isn't kept (LiveATC doesn't allow redistribution).
- `eqmatch.py`: shapes a voice's average spectrum to a reference (1/3-octave, 250-2800 Hz, at most ±18-24 dB).
  Input: 16 kHz mono s16le raw files.
- `ltas_target.py`, `denoise.py`: make a target from a noisy recording (the noise is taken from a quiet stretch; the
  time window is in the script, change it per recording). RNNoise (`ffmpeg -af arnndn=m=<model>`, models from
  GregorR/rnnoise-models) cleans a recording for listening.

Recording a LiveATC stream (it refuses scripts; play it in a browser):
`timeout 30 parecord --device=@DEFAULT_MONITOR@ --file-format=wav <scratch>/klax.wav`. Its D-ATIS text, to make
the same message: `https://datis.clowd.io/api/<icao>` (redirects to atis.info).

Local samples (gitignored, `dev/voice/samples/`): the tuned voices (`voices/`, 20-23 are the LAX info Q tests, 21/23
A/B against the real one) and the LAX recordings with spectrograms (`recordings/`). Not in git: LiveATC audio may
not be redistributed.

The radio's test clip (#97) is gone (2026-12-09): every text station now says the seven test items of
`klatt/items.txt`, rendered in game by our Klatt (`lua/ge/extensions/beamngFlight/speech.lua`) from espeak-ng's
phonemes, timing and pitch (`klatt/export_test.py` writes them to `lua/ge/extensions/beamngFlight/data/speech_test.lua`),
until the front end exists (#95).
