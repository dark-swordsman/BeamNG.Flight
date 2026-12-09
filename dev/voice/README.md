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

The radio's test clip (#97, `ui/modules/apps/BeamNGFlight/radio/test-voice.ogg`, played by every text station until
the speech engine exists, #95): three items with the setup above (espeak-ng 1.52, `en-us+atis1`, `-s 150`, one call
each: "Automated weather information.", "Voice not available yet.", "This is a radio test."), joined with 750 ms of
silence and 2 s at the end, then `ffmpeg -filter_complex "...concat...,aresample=16000,loudnorm=I=-16:TP=-1:LRA=11"
-ac 1 -c:a libopus -b:a 24k`. No EQ to the target tone (the radio's band does most of it).
