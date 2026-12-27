# Radio system (#48)

One radio system that every radio feature plugs into: ATIS first (#61), then navaid idents and NAV reception, ATC
(#49), other players' voices. Stations transmit, receivers tune them, an audio panel picks what the pilot hears and
where the mic goes, and the UI plays it through a radio-sounding chain. Sources: `docs/references/radios.md`.

Status: agreed with dark, 2026-12-08 (reception rate proposed). First slice built (#97, 2026-12-09): stations,
reception, COM 1 and the audio out. RADIO page, first part (#99, 2026-12-27): COM 1 on the MFD, frequencies
from INFO into standby; the rest of the panel stays on #99.

## How real units do it (what we follow)

From a typical panel COM radio and audio panel (docs/references/radios.md, "Receivers, audio panels and stations"):

- **COM radio**: an active and a standby frequency. You tune standby (outer knob MHz, inner knob kHz) and swap it
  in with the flip-flop key. 118.000-136.975 MHz in 25 kHz steps (8.33 kHz in Europe, an option). Volume and an
  automatic squelch, which can be overridden (you then hear the hiss). Monitor: listen to standby as well, the
  active frequency taking over when it receives. Holding flip-flop puts 121.5 (emergency) in active. With a position,
  the radio shows the nearest station's name for the tuned frequency. Recent and user frequency lists, a database
  of nearby frequencies.
- **Audio panel**: transmit buttons choose the COM the mic transmits on, and always turn on listening to it; receive
  buttons add other radios (COM 2, NAV 1 / 2 idents, ADF, markers). Monitor mode: the transmit radio mutes the other
  COM while it receives. If the panel fails, the pilot's headset goes straight to COM 1.
- **ATIS** (and AWOS / ASOS): broadcast continuously, so tuning in starts mid-message; receivable within a service
  volume (arrival ATIS normally 20-60 NM, up to 25,000 ft AGL), usually on the airport's surface too.
- **Reception**: VHF is line of sight: a station is heard only above its radio horizon and within its range. VHF COM
  is AM: two stations on one frequency garble each other.

Deliberate differences: no intercom, crew positions, split mode or music inputs (one pilot); "strongest station
wins" instead of AM garble for now (`LATER:`); no terrain shadowing at first.

## The parts

```
stations (GE Lua)  ->  reception (GE Lua)  ->  receivers + audio panel (GE Lua, state)  ->  audio out (UI, Web Audio)
   text / file / morse / external                 COM1, later COM2, NAV, ADF, MKR              one channel per heard receiver
```

1. **Stations**: something that transmits: `{ id, kind ('atis', 'awos', 'navaid', 'atc', 'player', ...), name, freq,
   lat, lon, elevFt, rangeNm, ceilingFtAgl, source }`. `freq` in kHz as an integer (118000-136975; 25 kHz or 8.33 kHz
   channels), so frequencies compare exactly. The source says how its audio is made:
   - `text`: words spoken by the speech engine (#95). A looping text station (ATIS) also has `loop = { startGameTime,
     lengthS }`, so where it is in its message follows the game clock.
   - `file`: a recorded clip (fallback voice, test tones).
   - `morse`: an identifier keyed in Morse (VOR / ILS / NDB idents; with #48's NAV radios).
   - `external`: audio from outside the game, arriving in frames (other players, a companion program).
2. **Reception** (GE Lua, 4 Hz, and at once for a receiver that's just been tuned, swapped or set to monitor): for
   each receiver's active (and monitored) frequency, the stations on it (looked up by frequency), their distance and
   whether the plane is within line of sight (1.23 × (√h_plane + √h_station) NM, the station's height from its
   airport's elevation; terrain shadowing later) and service volume. Signal 0-1: full inside ~70% of the range,
   falling to 0 at its edge. The strongest station wins. The UI hears of a receiver only when its station or signal
   changes noticeably. The rate is about what you'd hear, not cost (a few stations per frequency, microseconds):
   at 250 kt the plane moves ~130 m a second against a 20-60 NM range, and Web Audio glides between updates. NAV
   needles (#98) are different: every frame for the one tuned station.
3. **Receivers** (GE Lua): one generic COM receiver, `{ active, standby, volume, squelch, monitor }`, made as many
   times as the plane has COM radios (`com = { [1] = ..., [2] = ... }`; airliners have three or four); later NAV,
   ADF and MKR receivers the same way. Kept across reloads like the autopilot bugs. Each gets the station it hears
   and the signal. The audio panel works over whatever receivers exist.
4. **Audio panel** (GE Lua): `{ mic = 'com1', rx = { com1 = true, ... }, monitor = false }`. Choosing a mic radio
   turns on its receive. At first: COM 1 only, mic and receive on.
5. **Audio out** (UI, Web Audio): one channel per receiver being heard. Each channel: the station's audio, then the
   radio chain (band 280-2700 Hz with a steep top, compression; tuned for ATIS in docs/feature-specs/atis.md), then
   the signal: as it weakens the voice gets quieter and the static a little louder (dark, 2026-12-08; the curve tuned
   by ear), static alone when squelch is overridden, the receiver's volume, then the master volume.

## Decided

1. **Mixing in Web Audio in the UI** (dark, 2026-12-08). It's heard in game but outside the game's mixer: it ignores
   the game's volume and plays while paused (docs/QUIRKS.md). So master volume = game master × Intercom slider (the
   rally co-driver's voice channel, the nearest thing to a headset) × our trim in dB (default 0, docs/SETTINGS.md),
   read from the game's settings by Lua; the radio goes quiet while the game is paused.
2. **Outside audio streams into the game** (dark, 2026-12-08): voices from outside come through game Lua into Web
   Audio and through our radio chain, rather than an outside program playing them itself.
3. **Strongest station wins** on a shared frequency (dark, 2026-12-08); AM garble later.
4. **Outside the game: a BeamNG.Earth companion add-on** (direction agreed 2026-12-08): one Python file that
   BeamNG.Earth installs and runs with its own Python, started from its Add-ons page (docs/QUIRKS.md). The UI can't
   open a microphone or reach local programs, so mic capture and any network voice live there; it talks to game Lua
   over TCP on 127.0.0.1. The same companion fetches online data (METAR / D-ATIS, #28). Measured: bandwidth is no
   constraint, about a frame of delay per hop (dev/companion_probe/README.md).
5. **Multiplayer: our own network first, through a Flight server anyone runs** (dark, 2026-12-15; replaces the
   BeamMP-first plan from #146 the same day). Voice and our data (frequency, push-to-talk, transponder, ATC) go
   through each player's companion to a **Flight server**: a program we publish with the code and never host
   ourselves, so we're no one's failure point; whoever runs a BeamNG.Earth or BeamMP server can run one beside it, or
   anyone for their friends. Why not BeamMP first: talkers need the companion for the mic anyway (the UI can't open
   one), and our own link gives full control (UDP, the codec, the rate) without BeamMP's launcher quirks, its
   game-version lock or a session switching other mods off. What's lost for now: other players' planes as vehicles
   (BeamMP's strength); they're data (radio, traffic page, map) until BeamNG.Earth's air traffic (#150) or a later
   feature. The layers stay generic so a BeamMP backend can come later (#147, parked). Abuse handling and accounts:
   later (dark: features first). Every player in a session runs the companion, listeners too (game Lua can't reach
   the network). Work: #151. Research: `beammp-research.md`. What goes over the network: the data chapter (#96).
6. **Radio panel: an MFD page first** (RADIO; dark, 2026-12-08, #99), built so it can also become a panel of its own
   later (the UI system may be reworked down the line).
7. **COM is generic** (dark, 2026-12-08): one receiver type, as many instances as the plane has. The first slice
   makes one; a second is one more instance once the RADIO page shows it.
8. **Fading signal**: lower volume, a little more static (dark, 2026-12-08), both in the UI's chain.
9. **Line of sight** from the station's airport elevation; terrain shadowing later (agreed 2026-12-08).
10. **Reception at 4 Hz**, at once on tuning (proposed 2026-12-08: costs nothing; faster changes nothing audible).

## The two contracts

Everything outside the radio core talks to it through these, so a radio panel, a companion or a multiplayer bridge
can be added without touching the core.

- **State out**: receivers (active / standby / volume / squelch / monitor), the audio panel, push-to-talk, the
  stations heard and their signal, the plane's position. The UI's radio panel reads it and sends changes back (tune,
  swap, select); a companion gets the parts it needs (the frequency it should listen on, push-to-talk).
- **Audio in**: a station's audio reaching a channel. `text` / `file` / `morse` are made in the UI (synthesized or
  loaded there); `external` arrives as frames from the companion through Lua: 8 kHz 16-bit mono (radio's band needs
  no more), 20 ms frames, a small jitter buffer in the UI; mu-law on the wire (#155, network.md "Voice"):
  `radio/voice.js` plays a player's frames on the receiver whose station they are.

Companion <-> Lua framing (built in #155): the companion's JSON lines, an audio frame as `netVoice` with its sound in
base64 (~220 bytes a frame, 50 a second per talker: far below what the link carries, quirks/beamng-earth.md), so no
binary framing was needed. Lua forwards the frames to the UI through guihooks ('BeamNGFlightVoice', once a game
frame, all that came).

## Where code runs

- `lua/ge/extensions/beamngFlight/radio.lua`: stations (from the airport data and other parts), reception, receivers,
  audio panel, settings and volume; one part in core's `pcall`, reporting `inactive` with a reason.
- `lua/ge/extensions/beamngFlight/speech.lua` + `klatt.lua`: the speech engine (#95), in game Lua: renders each
  item of a text station's message when the UI asks for it, sends it as a WAV in base64 ('BeamNGFlightSpeech').
- UI: a radio audio module (no app on screen needed, like the mod's other UI code), owning the AudioContext and the
  channels; it plays the spoken items, it doesn't make them.
- Companion (later): `companion/` in the repo, released as its own asset for BeamNG.Earth's Add-ons page.

## First slice (for #61)

One generic COM receiver (COM 1), audio panel fixed to it; stations: each airport's ATIS (or AWOS / ASOS) frequency from our data (#37)
as a looping `text` station; reception; one audio-out channel with the radio chain and the volume rule; tuning from a
temporary control (the MFD's airport info, or a dev command) until the RADIO page exists (#99). No transmit, no NAV, no
companion.

## Open

1. **Game time vs. real time for loops** (later, dark 2026-12-08): the message position follows the game clock, but
   speech plays at real speed; on slow motion or a time jump, re-sync at the next item boundary or ignore it.
   `LATER:` in the code when it's built.
2. **The fade curve** (a path-loss model instead of the fixed edge: #104): the 70% / edge shape and how much quieter / noisier; tune by ear against real recordings near
   the edge of a range.
