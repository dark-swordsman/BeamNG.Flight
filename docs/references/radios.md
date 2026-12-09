# Radios and automated voices: references

How real automated weather broadcasts (ATIS, ASOS, AWOS) sound and are built, for ATIS (#61) and the radio layer
(#48). Started 2026-12-08; receivers and audio panels at the end, for docs/feature-specs/radio.md.

## Automated voices

No FAA rule picks a particular voice. The rules ask for a "computer-generated voice", a fixed vocabulary and a
fixed message order; each maker supplied its own voice.

- **ASOS User's Guide**, NOAA / NWS, March 1998. <https://www.weather.gov/media/asos/aum-toc.pdf>
  - 6.5 (p. 54): voice messages are "computer-generated", spoken at 100 words a minute. Each starts with the
    location, "AUTOMATED WEATHER OBSERVATION" and the UTC (zulu) time. Each element has a spoken prefix
    ("temperature four dew point three"); a missing element is said as "missing"; "remarks" follows the altimeter.
    Words come from "the approved ASOS voice vocabulary" (Appendix D, p. D1: not in this PDF, to find).
  - Wind direction is spoken in magnetic degrees, rounded to 10° (the METAR has it in true).
- **AC 150/5220-16E**, Automated Weather Observing Systems (AWOS) for Non-Federal Applications, FAA, with Change 1
  (2017). <https://www.faa.gov/documentLibrary/media/Advisory_Circular/AC_150_5220-16E_w-chg1.pdf>
  - Output by "computer-generated voice" on a VHF frequency or a navaid's voice channel; a tone between messages
    (and only between them). At towered airports AWOS uses the ATIS frequency. (From a search summary: section
    numbers to check in the PDF before relying on details.)
  - 16D (2011): service volume normally up to 10,000 ft AGL and 25 nm.
- **NOAA Weather Radio voices**, NWS. <https://www.nws.noaa.gov/nwr/info/newvoice.html>
  - Not aviation, but the best documented case of "official robot voices" over the years: DECtalk "Paul" (the
    Console Replacement System, late 1990s), the Speechify voices "Donna" and "Craig" (2002), then "Tom" (2003),
    then a new "Paul" with the Broadcast Message Handler (2016). Secondary for the exact dates:
    <https://en.wikipedia.org/wiki/NOAA_Weather_Radio>, <https://en.wikipedia.org/wiki/DECtalk>.
- **DECtalk speaker definitions**, DECtalk (Digital, later Fonix) documentation, Appendix D "Speaker definitions for
  standard (predefined) DECtalk voices"; a copy in the DECtalk source on GitHub,
  <https://github.com/dectalk/dectalk/blob/develop/src/Txt16bit/apndx_d.txt> (code not used: its licence is unclear).
  - Huge Harry, the deep male voice said to be heard on automated ATIS (unconfirmed: a search answer, to check against
    recordings): head size 115 (Paul 100), F4 3300 / F5 3850 Hz, bandwidths B4 200 / B5 240, breathiness 0,
    smoothness 12, richness 86, average pitch 89 Hz, pitch range 80%. Our espeak-ng "harry" variant starts from these
    (formants 1-3 at 85%, pitch 74-104 Hz; measured median 90 Hz).
- **Fonix DECtalk 5.01-E1 User Guide**, SpeechFX, 2012. A copy: <https://manualzz.com/doc/7326177/dectalk-5.01-e1-user-guide>
  (refuses scripts; opens in a browser).
  - "Changing Gender and Head Size" (p. 36-37): head size 115 = a vocal tract 15% longer, formants scaled to about
    85%; Harry's deep voice comes partly from head size 115.
  - "Changing Voice Quality" (p. 38-39): smoothness tilts the voicing spectrum (0 brilliant, 100 smooth, up to
    -30 dB at the top); richness brightens lower down; laryngealization makes it creaky.
  - "Changing Pitch and Intonation" (p. 40-42): f0' = ap + (f0 - 120) * pr / 100; pr 0 is a monotone; hat rise 0
    removes the phrase rise and fall. The guide's robot example is Harry flat at 90 Hz, `[:nh][:dv ap 90 pr 0]`.
    Harry's quickness 10 (slow pitch changes, a ~100 ms time constant).
  - Default pauses (p. 27): about half a second after a period and a sixth of a second after a comma, at 200 wpm.
- **Listening to real automated ATIS** (dark, LiveATC, 2026-12-08; secondary, by ear): no sentence intonation (no
  falling "full stop" at the end of items), about 750 ms of silence between items.
- **Measured from a 28 s LAX automated ATIS recording** (LiveATC, 2026-12-09, info Q; secondary; recording kept
  out of the repo): pitch median 97 Hz, 10-90% 82-150 Hz, low at the start and end of each item and falling at the
  end; silences between items 0.9-1.2 s (to -30 dB below the loud parts; heard as ~750 ms), between words within an
  item under 0.35 s, words mostly running together; band 300-2700 Hz with a sharp top; spectrum 15-18 dB stronger at
  300-400 Hz than at 1 kHz, falling steeply above 2 kHz.

## Receivers, audio panels and stations

For the radio system (docs/feature-specs/radio.md, #48). Added 2026-12-08.

- **Aeronautical Information Manual (AIM)**, FAA, current edition, 4-1-13 "Automatic Terminal Information Service
  (ATIS)". <https://www.faa.gov/air_traffic/publications/atpubs/aim_html/chap4_section_1.html>
  - ATIS is "the continuous broadcast of recorded noncontrol information", on a discrete VHF frequency or a navaid's
    voice channel: so it's always on, and tuning in mid-broadcast starts mid-message.
  - Arrival ATIS: "normally a protected service volume of 20 NM to 60 NM from the ATIS site and a maximum altitude
    of 25,000 feet AGL"; departure ATIS at most 5 NM and 100 ft AGL; usually receivable on the airport's surface.
  - Updated with each official hourly and special weather report, and when the runway or approach in use changes
    (new letter).
- **GTR 225/225A/225B Pilot's Guide**, Garmin, 190-01182-00 Rev. D. <https://static.garmin.com/pumac/190-01182-00_d.pdf>
  A typical panel-mounted COM radio.
  - 1.1 (p. 1-1): 118.000 to 136.975 MHz in 25 kHz steps by default; 8.33 kHz steps as a configuration (Europe).
  - 1.2 (p. 1-2): volume and automatic squelch on one knob; pressing it overrides the squelch ("SQ" shown).
  - 2.1 (p. 2-1): a new frequency is tuned in the standby window (outer knob MHz, inner knob kHz) and made active with
    the flip-flop key; tuning standby isn't blocked while transmitting; with a position source the nearest station's
    identifier is shown for the tuned frequency.
  - 2.2 (p. 2-2): monitor: listen to standby as well as active; when the active frequency receives a signal the radio
    switches back to it.
  - 2.5 (p. 2-5): holding flip-flop ~2 s puts the emergency channel (121.5) in active, the old active to standby.
  - 3.2 (p. 3-2 to 3-6): recent and user frequency lists; database lookup of nearby airports', centres', flight
    service and weather frequencies.
  - 3.2.3 (p. 3-4): database frequencies recalled by a station's identifier, then picked by frequency type, and put
    in active or standby. Sets no order for the types: the MFD's INFO page (#37) lists weather first, then the order
    a departure uses them (our choice).
- **PMA450B Pilot Guide**, PS Engineering, 202-450-0600 Rev. 11, April 2025.
  <https://ps-engineering.com/assets/docs/PMA450B_PG.pdf> A typical audio selector panel.
  - p. 3: when the panel is off or fails, the pilot's headset is wired straight to COM 1 (fail-safe).
  - p. 3-4: the transmit buttons pick the COM the mic transmits on, and select that radio's receive too ("you will
    never find yourself transmitting on a radio that you aren't listening to"); receive buttons add other radios to
    listen to; the panel remembers a radio that was only being listened to.
  - p. 4: split mode (pilot on COM 1, copilot on COM 2): a crew feature, not for us.
  - p. 5: monitor mode: the radio selected for transmit mutes the other COM when it receives ("ATC communication will
    instantly mute the weather broadcast").
  - p. 6: NAV receiver audio (idents) selected by its own buttons.
  - p. 7: marker beacon lamps and tones: outer 400 Hz dashes (blue), middle alternating (amber), inner 3000 Hz dots
    (white); the receiver is always on, MKR selects its audio.
- **Aeronautical Information Manual (AIM)**, FAA, current edition, 7-1-10 "Weather Observing Programs" (AWOS, ASOS).
  <https://www.faa.gov/air_traffic/publications/atpubs/aim_html/chap7_section_1.html> (the site refuses some
  scripts; a browser user agent works).
  - "ASOS/AWOS transmissions on a discrete VHF radio frequency are engineered to be receivable to a maximum of 25 NM
    from the ASOS/AWOS site and a maximum altitude of 10,000 feet AGL": radio.lua's service volume for AWOS / ASOS
    (#97).
- **Radio line of sight**: the usual approximation for VHF, range in NM about 1.23 × (√h1 + √h2) with the heights in
  feet. Standard radio-horizon formula; secondary (no FAA document found yet that states it; to cite one).
