# Radios and automated voices: references

How real automated weather broadcasts (ATIS, ASOS, AWOS) sound and are built, for ATIS (#61) and the radio layer
(#48). Started 2026-12-08; the radio and audio panel sources come with the radio spec.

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
    (formants 1-3 scaled by 100/115, pitch 74-104 Hz; measured median 90 Hz).
