#!/usr/bin/env python3
"""Build the mod's airport data file from OurAirports (docs/feature-specs/airports.md).

    tools/build_airports.py                 download OurAirports' airports, runways, airport-frequencies and navaids
    tools/build_airports.py --from DIR      read them from DIR instead (e.g. BeamNG.Earth's cache, which has only the
                                            first two: the others are then downloaded)

Writes lua/ge/extensions/beamngFlight/data/airports.tsv (gitignored; tools/release.sh builds it for each release).
OurAirports' data is public domain.

Format (tab-separated, UTF-8, one record per line; the loader is beamngFlight/airports.lua):
    #beamngFlight-airports <version> <built, UTC> <airports> <runways> <frequencies> <navaids>
    A ident type name lat lon elev_ft icao iata gps country municipality
    R length_ft width_ft surface lighted le_ident le_lat le_lon le_elev_ft le_hdg_true le_displaced_ft
      he_ident he_lat he_lon he_elev_ft he_hdg_true he_displaced_ft
    F type khz description
    N ident type name lat lon elev_ft khz country dme_channel dme_lat dme_lon dme_elev_ft slaved_var_deg
      magvar_deg usage power airport
R and F lines belong to the A line above them (its runways, then its frequencies). N lines (navaids: VOR, NDB,
DME, TACAN and their pairings) stand alone, after all the airports. Empty field = unknown. A loader skips record
types it doesn't know, so new ones can be added without breaking an older loader; the version changes only when an
existing record's fields change.

Frequencies are integers in kHz (118.075 MHz -> 118075; NDBs are already in kHz), so they compare exactly. Every
positive frequency is kept, HF and military UHF included: a radio filters to its own band. Types are OurAirports' own
(TWR, CTAF, ATIS, UNIC, ...: free text, not a fixed list).
"""
import argparse
import csv
import datetime
import io
import os
import sys
import urllib.request

FORMAT_VERSION = 2
URL = 'https://davidmegginson.github.io/ourairports-data/'
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..',
                   'lua', 'ge', 'extensions', 'beamngFlight', 'data', 'airports.tsv')
SKIP_TYPES = {'closed', 'balloonport'}


def read_csv(name, src):
    if src and os.path.exists(os.path.join(src, name)):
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


def khz(s, scale):
    # frequency in kHz as an integer string; '' when missing or not positive (a few rows have 0)
    try:
        v = round(float(s) * scale)
    except (TypeError, ValueError):
        return ''
    return str(v) if v > 0 else ''


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--from', dest='src', help='folder with the CSVs (any missing are downloaded)')
    ap.add_argument('--out', default=OUT)
    a = ap.parse_args()

    airports = read_csv('airports.csv', a.src)
    runways = read_csv('runways.csv', a.src)
    freqs = read_csv('airport-frequencies.csv', a.src)
    navaids = read_csv('navaids.csv', a.src)

    by_airport = {}
    for r in runways:
        if r.get('closed') == '1':
            continue
        by_airport.setdefault(r['airport_ref'], []).append(r)

    freqs_by_airport = {}
    for r in freqs:
        k = khz(r['frequency_mhz'], 1000)
        if k:
            freqs_by_airport.setdefault(r['airport_ref'], []).append(['F', clean(r['type']).upper(), k,
                                                                      clean(r['description'])])

    lines, n_ap, n_rw, n_fq, n_nv = [], 0, 0, 0, 0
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
        for f in freqs_by_airport.get(r['id'], []):
            n_fq += 1
            lines.append('\t'.join(f))

    for r in navaids:
        lat, lon = num(r['latitude_deg'], '%.6f'), num(r['longitude_deg'], '%.6f')
        if not lat or not lon:
            continue
        n_nv += 1
        lines.append('\t'.join(['N', clean(r['ident']), clean(r['type']), clean(r['name']), lat, lon,
                                num(r['elevation_ft'], '%.0f'), khz(r['frequency_khz'], 1), clean(r['iso_country']),
                                clean(r['dme_channel']), num(r['dme_latitude_deg'], '%.6f'),
                                num(r['dme_longitude_deg'], '%.6f'), num(r['dme_elevation_ft'], '%.0f'),
                                num(r['slaved_variation_deg'], '%.1f'), num(r['magnetic_variation_deg'], '%.1f'),
                                clean(r['usageType']), clean(r['power']), clean(r['associated_airport'])]))

    built = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    header = '#beamngFlight-airports\t%d\t%s\t%d\t%d\t%d\t%d' % (FORMAT_VERSION, built, n_ap, n_rw, n_fq, n_nv)
    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    tmp = a.out + '.tmp'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        f.write(header + '\n' + '\n'.join(lines) + '\n')
    os.replace(tmp, a.out)
    print('wrote %s: %d airports, %d runways, %d frequencies, %d navaids, %.1f MB'
          % (os.path.relpath(a.out), n_ap, n_rw, n_fq, n_nv, os.path.getsize(a.out) / 1e6))


if __name__ == '__main__':
    sys.exit(main())
