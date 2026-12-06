# Moving map: references

What real units' moving maps do, from their documentation, for the MFD map's layers (#32): relative terrain shading,
the track vector, the map softkey's layer menu. Checked 2026-12-06.

## Documents

**[FAA-AAH]** FAA, *Advanced Avionics Handbook*, FAA-H-8083-6 (2009), chapter 5 "Information Systems", "Terrain
Display". Primary, generic. Read through the copy at http://avstop.com/ac/Advanced_Avionics_Handbook/5-7.html (a
secondary host; the handbook itself:
https://www.faa.gov/regulations_policies/handbooks_manuals/aviation/advanced_avionics_handbook).

**[GI275-PG]** Garmin, *GI 275 Pilot's Guide*, 190-02246-01 Rev. H, "HSI Map" / "Map" pages (relative terrain, track
vector). Primary, one maker's unit. https://static.garmin.com/pumac/190-02246-01_h.pdf

**[AERA760-PG]** Garmin, *aera 760 Pilot's Guide*, 190-02674-00 Rev. D, terrain. Primary, one maker's portable.
https://static.garmin.com/pumac/190-02674-00_d.pdf

## What we took

- **Relative terrain colours** [FAA-AAH] [GI275-PG] [AERA760-PG]: terrain above the plane or less than 100 ft below it
  red, 100 to 1000 ft below yellow, lower black (nothing). The same thresholds across makers (one, GRT, uses 500 ft;
  the aera makes the 1000 ft one a setting). Ours: `mapBase.js` `drawTerrain`, fixed 100 / 1000 ft. Difference: our
  heights are bare ground from BeamNG.Earth (no obstacles), on a grid of 40 points across the view, not a terrain
  database.
- **Track vector** [GI275-PG]: a dashed line from the plane along the ground track to where it will be after a
  look-ahead time: 30 s, 60 s (default), 2, 5, 10, 20 min, or off. Ours: the same steps and default
  (`SETTINGS.mapTrackVectorSteps`), straight (no turn prediction), cyan at night as theirs.
- **Map layers from one softkey**: real units' MAP softkey opens a row of layer keys (topo, terrain, ...) ending in
  BACK. Ours: MAP → TOPO / SAT / TERRAIN / TRK / BACK. Page numbers not noted; general practice across the guides
  above.
