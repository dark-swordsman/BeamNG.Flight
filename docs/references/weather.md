# Weather data: references

Where real weather reports come from and the rules for using them: the companion add-on's METAR service
(docs/feature-specs/companion.md, #107), read by the ATIS (#61). Started 2026-12-09.

- **Aviation Weather Center Data API**, NOAA / NWS (aviationweather.gov), v4.40 as of 2026-12-09.
  <https://aviationweather.gov/data/api/> (OpenAPI: <https://aviationweather.gov/data/schema/openapi.yaml>)
  - "Using the API": METARs at `/api/data/metar` (`ids=` or `bbox=lat0,lon0,lat1,lon1`, `format=json`); a custom
    user agent asked for; "maximum 100 requests per minute", exceeding it gets the address blocked; most endpoints
    return at most 400 entries; 204 for a valid request with no data; up to 30 days of data. "Please keep requests
    limited in scope and frequency": cache files for larger queries.
  - "Cache Files": <https://aviationweather.gov/data/cache/metars.cache.csv.gz> (and XML), every current METAR worldwide, updated once a minute
    (measured 2026-12-09: 5,229 stations, 280 KB gzipped, only reports from the last ~90 minutes).
  - Measured 2026-12-09 (our use, secondary): a 2° x 2.5° box held 15-37 stations, 7-17 KB of JSON (4 KB gzipped);
    a report reaches the API about 3 minutes after its observation (KLAX 17:53 Z, received 17:56); most stations
    report hourly (US mostly at :53-:56, many others at :00, some half-hourly), specials between.
  - JSON fields we read: `icaoId`, `name`, `lat`, `lon`, `elev` (m), `obsTime` (unix s), `metarType`, `rawOb`,
    `temp`, `dewp`, `wdir` (degrees true, or `"VRB"`), `wspd`, `wgst` (kt), `visib` (statute miles: a number, or
    `"10+"` / `"6+"`), `altim` (hPa), `cover` (incl. `CAVOK`), `clouds` (`[{cover, base}]`, base in ft; `OVX` with
    the vertical visibility as base), `wxString`. The varying wind direction (`250V020`) is only in `rawOb`.
- **FAA JO 7110.65**, Air Traffic Control, current edition, 2-9-3 "Content" (ATIS).
  <https://www.faa.gov/air_traffic/publications/atpubs/atc_html/chap2_section_9.html>
  - The ATIS message's order: airport name, phonetic letter, time of the latest weather (UTC), wind, visibility,
    obstructions to vision, present weather (sky condition, temperature, dew point, altimeter, density altitude
    advisory, pertinent remarks), approaches and runways in use, departure runways if different, closures, NOTAMs,
    bird activity, ...; sky, visibility and obstructions may be left out with a ceiling above 5,000 ft and visibility
    over 5 miles. For #61.
  - ASOS / AWOS is the primary source of wind and altimeter at equipped airports, and the ATIS uses the magnetic wind.
