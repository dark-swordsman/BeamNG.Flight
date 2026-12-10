# Jet engine thrust: references

How much thrust a real low-bypass turbofan makes and how it falls with height and speed, for making a plane mod's
thrust realistic (#115, the 737-100 and its JT8D-7). Checked 2026-12-10.

## Documents

**[A16WE]** FAA, *Type Certificate Data Sheet A16WE* (Boeing 737), Revision 57, section I "Model 737-100", page 1.
Primary. https://upload.wikimedia.org/wikipedia/commons/d/d0/A16WE_Rev_57.pdf (copy; the FAA's own is on
https://drs.faa.gov).

**[ACAP-737CL]** Boeing, *737 Airplane Characteristics for Airport Planning* (737-100 through -500), D6-58325-6
Rev E, November 2023. Primary. https://www.boeing.com/content/dam/boeing/v2/airports/acaps/737CL_REV_E.pdf

**[CR-134664]** Pratt & Whitney, *JT8D Refan Engine Program, Phase I Final Report*, NASA CR-134664 (PWA-4790),
1974: the JT8D-109, a JT8D-9 rebuilt with a bigger fan (bypass ratio 2.0 against the JT8D-9's 1.05). Primary.
https://ntrs.nasa.gov/api/citations/19740019182/downloads/19740019182.pdf

**[TM-X-71705]** NASA, *JT8D refan program* summary, NASA TM X-71705, 1975. Primary.
https://ntrs.nasa.gov/api/citations/19750015498/downloads/19750015498.pdf

## What we took

- **Static thrust** [A16WE] p. 1: the 737-100's JT8D-7 / -7A / -7B make 14,000 lbf (62.3 kN) takeoff static thrust,
  standard day, sea level (5 minutes), and 12,600 lbf (56.0 kN) maximum continuous. The JT8D-9 makes 14,500 lbf.
- **Thrust against speed at sea level** [CR-134664] figure 53, p. 87 (JT8D-109, 84 °F day): takeoff thrust falls from
  16,600 lbf static to about 14,400 at 120 kt true airspeed (0.87), 13,100 at 200 kt (0.79) and 12,250 at 270 kt
  (0.74).
- **Thrust at height** [CR-134664] section on ratings, p. 81-82 (JT8D-109): maximum cruise thrust at 30,000 ft and
  Mach 0.80 is 4,720 lbf, 0.28 of the 16,600 lbf sea-level takeoff thrust. At sea level the ratings run takeoff 16,600,
  maximum climb and continuous 14,700, maximum cruise 13,200 lbf.
- **Thrust a jet needs in cruise** [TM-X-71705] p. 13: the installed cruise thrust at 30,000 ft and Mach 0.80 was
  estimated at 3,600 lbf per engine for the DC-9-32 and 4,000 lbf for the 727-200 (both JT8D-9).
- **Takeoff** [ACAP-737CL] figure 3.3.1, p. 3-10: the 737-100 (JT8D-7) needs an FAA takeoff runway length (with an
  engine failure allowed for) of roughly 3,500-4,000 ft at 84,000 lb (38 t) at sea level on a standard day, flaps 15
  or 5; 100,000 lb is its maximum design takeoff weight.
- **Cruise** [ACAP-737CL] figure 3.2.1, p. 3-2: the 737-100's payload / range chart is for long-range cruise at
  30,000 ft (standard day, JT8D-7); the document gives no cruise Mach. NASA CR-134553 (Boeing, the refan JT8D on the
  737) uses a 737 cruise condition of Mach 0.78 at 25,000 ft (from its summary, not checked in the document itself).
- **Weights** [ACAP-737CL] table 2.1.1, p. 2-2: the 737-100's operating empty weight is 58,600-62,000 lb
  (26.6-28.1 t), maximum takeoff weight 97,000-110,000 lb (44.0-49.9 t), usable fuel 23,718 lb (10.8 t). The plane
  mod's 37,974 kg (83,700 lb) is an empty plane plus about 11 t of fuel and payload: a realistic mid weight.

The lapse figures come from the refan engine, which has twice the JT8D-7's bypass ratio. A higher bypass engine loses
thrust faster with speed, so the JT8D-7 keeps somewhat more than these figures at speed; we use them as the nearest
primary data. A secondary rule of thumb from aircraft performance texts, thrust ≈ static × (density ratio)^0.7 ×
(a falling function of Mach) below the tropopause, fits them (#115).
