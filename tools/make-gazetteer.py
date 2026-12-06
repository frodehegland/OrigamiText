#!/usr/bin/env python3
"""Builds Origami Text Vision/Globe/origami-gazetteer.json (5 Dec 2026).

The offline gazetteer the headset reads to put place names on the Globe:
countries keyed by the flag codes of Flags/flag-index.json (so CubeFlags'
names and aliases find them), each at the area centroid of its largest
polygon; populated places, cities and first-level regions (states,
provinces) by name — [name, lat, lon, kind, country, population (0 unknown),
1 when another place far away shares the name]. Sources, all from Interatlas's Resources: Natural Earth
(public domain) — ne_50m_admin_0_countries, ne_110m_populated_places,
ne_10m_admin_1_states_provinces — and cities.csv (largest first); and
GeoNames' towns of 15,000 people or more (CC BY 4.0, geonames.org), from
https://download.geonames.org/export/dump/cities15000.zip, unzipped.

    python3 tools/make-gazetteer.py [Interatlas Resources folder] [cities15000.txt]
"""
import json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RES = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/Documents/Interatlas/Interatlas/Resources")
GEONAMES = sys.argv[2] if len(sys.argv) > 2 else "/tmp/places/cities15000.txt"
OUT = os.path.join(ROOT, "Origami Text Vision", "Globe", "origami-gazetteer.json")
FLAGS = os.path.join(ROOT, "Origami Text Vision", "Flags", "flag-index.json")


def ring_area_centroid(ring):
    a = cx = cy = 0.0
    for (x0, y0), (x1, y1) in zip(ring, ring[1:] + ring[:1]):
        f = x0 * y1 - x1 * y0
        a += f
        cx += (x0 + x1) * f
        cy += (y0 + y1) * f
    if abs(a) < 1e-12:
        xs, ys = zip(*ring)
        return 0.0, sum(xs) / len(xs), sum(ys) / len(ys)
    return abs(a) / 2, cx / (3 * a), cy / (3 * a)


def centroid(geometry):
    polys = geometry["coordinates"] if geometry["type"] == "MultiPolygon" else [geometry["coordinates"]]
    best = max((ring_area_centroid([tuple(p[:2]) for p in poly[0]]) for poly in polys), key=lambda t: t[0])
    return round(best[2], 3), round(best[1], 3)   # lat, lon


countries_ne = {}
for f in json.load(open(os.path.join(RES, "ne_50m_admin_0_countries.geojson")))["features"]:
    countries_ne[f["properties"]["adm0_a3"]] = centroid(f["geometry"])

# Not countries in Natural Earth, but named as countries.
extra = {"gb-eng": (52.6, -1.5), "gb-sct": (56.8, -4.2), "gb-wls": (52.4, -3.7), "gb-nir": (54.6, -6.7),
         "xk": (42.6, 20.9), "eu": (50.1, 9.0)}
countries = {}
for entry in json.load(open(FLAGS))["flags"]:
    code = entry["code"]
    a3 = entry.get("alpha3")
    if a3 in countries_ne:
        countries[code] = countries_ne[a3]
    elif code in extra:
        countries[code] = extra[code]
# Kosovo and a few others carry their own Natural Earth codes.
for code, a3 in {"xk": "KOS", "x-ncy": "CYN", "x-sol": "SOL"}.items():
    if a3 in countries_ne:
        countries[code] = countries_ne[a3]

places = {}   # folded name -> [name, lat, lon, kind, country, population, largest rival far away (-1 none)]


def keep(name, lat, lon, kind, country, rank):
    if not name:
        return
    key = name.casefold()
    old = places.get(key)
    order = {"city": 0, "region": 1}
    if old is None:
        places[key] = [name, round(lat, 3), round(lon, 3), kind, country or "", rank, -1]
        return
    far = abs(old[1] - lat) + abs(old[2] - lon) > 1.5
    if (order[kind], -rank) < (order[old[3]], -old[5]):
        # The newcomer wins; the old one is its rival if far away.
        rival = max(old[6], old[5]) if far else old[6]
        places[key] = [name, round(lat, 3), round(lon, 3), kind, country or "", rank, rival]
    elif far:
        old[6] = max(old[6], rank)


def shared(v):
    """Another place of the name far away, and not a tenth the size: a guess."""
    rank, rival = v[5], v[6]
    return rival >= 0 and (rank <= 1 or rival <= 1 or rival * 10 >= rank)


for f in json.load(open(os.path.join(RES, "ne_110m_populated_places.geojson")))["features"]:
    p = f["properties"]
    for name in {p.get("name"), p.get("nameascii")}:
        keep(name, p["latitude"], p["longitude"], "city", p.get("adm0_a3"), p.get("pop_max") or 0)

rows = open(os.path.join(RES, "cities.csv"), encoding="utf-8").read().splitlines()
for i, line in enumerate(rows):
    parts = line.rsplit(",", 2)
    if len(parts) != 3:
        continue
    try:
        lat, lon = float(parts[1]), float(parts[2])
    except ValueError:
        continue
    # No population given: kept only where no other source names it.
    keep(parts[0].strip(), lat, lon, "city", "", 1)

# GeoNames: geonameid, name, asciiname, alternatenames, lat, lon, class,
# code, country, cc2, admin1-4, population, …
for line in open(GEONAMES, encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    if len(f) < 15:
        continue
    pop = int(f[14] or 0)
    for name in {f[1], f[2]}:
        keep(name, float(f[4]), float(f[5]), "city", f[8], pop)

for f in json.load(open(os.path.join(RES, "ne_10m_admin_1_states_provinces.geojson")))["features"]:
    p = f["properties"]
    try:
        lat, lon = centroid(f["geometry"])
    except Exception:
        continue
    keep(p.get("name"), lat, lon, "region", p.get("adm0_a3"), 0)

continents = {"Africa": (2, 21), "Antarctica": (-80, 0), "Asia": (44, 90), "Europe": (52, 15),
              "North America": (45, -100), "South America": (-15, -60), "Oceania": (-22, 140),
              "Australasia": (-25, 145), "Middle East": (29, 45), "Scandinavia": (63, 15),
              "Caribbean": (17, -72), "Central America": (13, -86), "Latin America": (-5, -65),
              "Southeast Asia": (8, 110), "East Asia": (35, 115), "Siberia": (62, 100),
              "Sahara": (23, 12), "Arctic": (80, 0), "Mediterranean": (37, 17),
              "Atlantic": (20, -40), "Pacific": (0, -160), "Indian Ocean": (-20, 80),
              "Silicon Valley": (37.39, -122.06), "Mesopotamia": (33.3, 44.4), "New England": (43.9, -71.5),
              "Midwest": (41.5, -90), "Balkans": (43, 21), "Baltic": (57, 21), "Himalayas": (28, 84),
              "Amazon Basin": (-4, -62), "Alps": (46.5, 10), "Patagonia": (-45, -69)}

out = {
    "source": "Natural Earth (public domain), Interatlas's cities.csv and GeoNames (CC BY 4.0, geonames.org); built by tools/make-gazetteer.py, 5 Dec 2026.",
    "countries": {k: list(v) for k, v in sorted(countries.items())},
    "areas": {k: list(v) for k, v in continents.items()},
    "places": sorted((v[:6] + [1 if shared(v) else 0] for v in places.values()), key=lambda v: v[0]),
}
json.dump(out, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
print(f"{len(countries)} countries, {len(continents)} areas, {len(places)} places -> {OUT} ({os.path.getsize(OUT)//1024} KB)")
