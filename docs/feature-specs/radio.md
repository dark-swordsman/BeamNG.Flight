# Radio system (#48)

One radio system that every radio feature plugs into: ATIS first (#61), then navaid idents and NAV reception, ATC
(#49), other players' voices. Stations transmit, receivers tune them, an audio panel picks what the pilot hears and
where the mic goes, and the UI plays it through a radio-sounding chain. Sources: `docs/references/radios.md`.

Status: draft, 2026-12-08 (shape and decisions 1-3 agreed with dark; the rest to review).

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
2. **Reception** (GE Lua, about 2 Hz): for each receiver's active (and monitored) frequency, the stations on it, their
   distance and whether the plane is within line of sight (1.23 × (√h_plane + √h_station) NM) and service volume.
   Signal 0-1: full inside ~70% of the range, falling to 0 at its edge. The strongest station wins.
3. **Receivers** (GE Lua): `com1 = { active, standby, volume, squelch, monitor }`, later `com2`, `nav1/2`, `adf`,
   `mkr`. Kept across reloads like the autopilot bugs. Each gets the station it hears and the signal.
4. **Audio panel** (GE Lua): `{ mic = 'com1', rx = { com1 = true, ... }, monitor = false }`. Choosing a mic radio
   turns on its receive. At first: COM 1 only, mic and receive on.
5. **Audio out** (UI, Web Audio): one channel per receiver being heard. Each channel: the station's audio, then the
   radio chain (band 280-2700 Hz with a steep top, compression; tuned for ATIS in docs/feature-specs/atis.md), hiss
   that grows as the signal fades (and when squelch is overridden), the receiver's volume, then the master volume.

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
5. **Multiplayer relay**: assume a dedicated server for now (audio is small); BeamMP or our own server decided when
   the feature gets close (dark, 2026-12-08). What goes over the network is listed in the data chapter (#96).

## The two contracts

Everything outside the radio core talks to it through these, so a radio panel, a companion or a multiplayer bridge
can be added without touching the core.

- **State out**: receivers (active / standby / volume / squelch / monitor), the audio panel, push-to-talk, the
  stations heard and their signal, the plane's position. The UI's radio panel reads it and sends changes back (tune,
  swap, select); a companion gets the parts it needs (the frequency it should listen on, push-to-talk).
- **Audio in**: a station's audio reaching a channel. `text` / `file` / `morse` are made in the UI (synthesized or
  loaded there); `external` arrives as frames from the companion through Lua: 8 kHz 16-bit mono (radio's band needs
  no more), 20-40 ms frames, a small jitter buffer in the UI. Encoding on the wire (raw PCM or mu-law) left to the
  companion issue.

Companion <-> Lua framing (later, with the companion): length-prefixed messages over one TCP connection, a type byte
(JSON state, audio frame), the stream id of an audio frame. Lua forwards audio frames to the UI as base64 through
guihooks (cheaper than executeJS at size; ~270 bytes a frame per voice at 60 fps).

## Where code runs

- `lua/ge/extensions/beamngFlight/radio.lua`: stations (from the airport data and other parts), reception, receivers,
  audio panel, settings and volume; one part in core's `pcall`, reporting `inactive` with a reason.
- UI: a radio audio module (no app on screen needed, like the mod's other UI code), owning the AudioContext, the
  channels and the speech engine (#95).
- Companion (later): `companion/` in the repo, released as its own asset for BeamNG.Earth's Add-ons page.

## First slice (for #61)

COM 1 only, audio panel fixed to COM 1; stations: each airport's ATIS (or AWOS / ASOS) frequency from our data (#37)
as a looping `text` station; reception; one audio-out channel with the radio chain and the volume rule; tuning from a
temporary control (the MFD's airport info, or a dev command) until the radio panel exists. No transmit, no NAV, no
companion.

## Open

1. **Radio panel UI**: an MFD page, its own panel next to the AP controller, or both (real cockpits: a separate radio
   or the integrated display's softkeys). Own issue.
2. **COM 2** in the first slice or later (cheap once COM 1 works; matters with monitor mode and ATC).
3. **Game time vs. real time for loops**: the message position follows the game clock (decided style: "the sim is the
   world"), but speech plays at real speed; on slow motion or a time jump, re-sync at the next item boundary.
4. **Signal model**: the 70% / edge fade is a guess; check against how ATIS sounds at the edge of its range.
5. **Where the line of sight is measured from**: station elevation from airport data; terrain shadowing later
   (BeamNG.Earth's ground heights).
