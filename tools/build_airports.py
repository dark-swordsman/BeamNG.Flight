#!/usr/bin/env python3
"""Build the mod's airport data file from OurAirports (docs/feature-specs/airports.md).

    tools/build_airports.py                 download airports.csv and runways.csv from OurAirports
    tools/build_airports.py --from DIR      read them from DIR instead (e.g. BeamNG.Earth's cache)

Writes lua/ge/extensions/beamngFlight/data/airports.tsv (gitignored; tools/release.sh builds it for each release).
OurAirports' data is public domain.

Format (tab-separated, UTF-8, one record per line; the loader is beamngFlight/airports.lua):
    #beamngFlight-airports <version> <built, UTC> <airports> <runways>
    A ident type name lat lon elev_ft icao iata gps country municipality
    R length_ft width_ft surface lighted le_ident le_lat le_lon le_elev_ft le_hdg_true le_displaced_ft
      he_ident he_lat he_lon he_elev_ft he_hdg_true he_displaced_ft
Each R line belongs to the A line above it. Empty field = unknown.
"""
import argparse
import csv
import datetime
import io
import os
import sys
import urllib.request

FORMAT_VERSION = 1
URL = 'https://davidmegginson.github.io/ourairports-data/'
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..',
                   'lua', 'ge', 'extensions', 'beamngFlight', 'data', 'airports.tsv')
SKIP_TYPES = {'closed', 'balloonport'}


def read_csv(name, src):
    if src:
        with open(os.path.join(src, name), encoding='utf-8', newline='') as f:
            return list(csv.DictReader(f))
    req = urllib.request.Request(URL + name, headers={'User-Agent': 'beamng-flight-build'})
    with urllib.request.urlopen(req, timeout=120) as r:
        return list(csv.DictReader(io.StringIO(r.read().decode('utf-8'), newline='')))


def clean(s):
    # (tabs and newlines would break the format; none expected, but the data is hand-edited by many people)
    return ' '.join((s or '').split())


def num(s, fmt):
    try:
        return fmt % float(s)
    except (TypeError, ValueError):
        return ''


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--from', dest='src', help='folder with airports.csv and runways.csv')
    ap.add_argument('--out', default=OUT)
    a = ap.parse_args()

    airports = read_csv('airports.csv', a.src)
    runways = read_csv('runways.csv', a.src)

    by_airport = {}
    for r in runways:
        if r.get('closed') == '1':
            continue
        by_airport.setdefault(r['airport_ref'], []).append(r)

    lines, n_ap, n_rw = [], 0, 0
    for r in airports:
        if r['type'] in SKIP_TYPES:
            continue
        lat, lon = num(r['latitude_deg'], '%.6f'), num(r['longitude_deg'], '%.6f')
        if not lat or not lon:
            continue
        n_ap += 1
        lines.append('\t'.join(['A', clean(r['ident']), r['type'], clean(r['name']), lat, lon,
                                num(r['elevation_ft'], '%.0f'), clean(r['icao_code']), clean(r['iata_code']),
                                clean(r['gps_code']), clean(r['iso_country']), clean(r['municipality'])]))
        for w in by_airport.get(r['id'], []):
            n_rw += 1
            f = ['R', num(w['length_ft'], '%.0f'), num(w['width_ft'], '%.0f'), clean(w['surface']),
                 '1' if w['lighted'] == '1' else '0']
            for end in ('le', 'he'):
                f += [clean(w[end + '_ident']), num(w[end + '_latitude_deg'], '%.6f'),
                      num(w[end + '_longitude_deg'], '%.6f'), num(w[end + '_elevation_ft'], '%.0f'),
                      num(w[end + '_heading_degT'], '%.1f'), num(w[end + '_displaced_threshold_ft'], '%.0f')]
            lines.append('\t'.join(f))

    built = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    header = '#beamngFlight-airports\t%d\t%s\t%d\t%d' % (FORMAT_VERSION, built, n_ap, n_rw)
    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    tmp = a.out + '.tmp'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        f.write(header + '\n' + '\n'.join(lines) + '\n')
    os.replace(tmp, a.out)
    print('wrote %s: %d airports, %d runways, %.1f MB' % (os.path.relpath(a.out), n_ap, n_rw,
                                                          os.path.getsize(a.out) / 1e6))


if __name__ == '__main__':
    sys.exit(main())
