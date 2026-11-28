"""Builds assets/map/munich.bin from an Overpass JSON export (OpenStreetMap).

Usage:
  curl --data-urlencode "data@tool/munich_map_query.overpassql" \
       https://overpass-api.de/api/interpreter -o raw.json
  python tool/build_munich_map.py raw.json assets/map/munich.bin

Format (little endian):
  magic b'MUC1', f64 south, west, north, east (quantisation box), u32 featureCount
  feature: u8 class, u16 ringCount, per ring: u32 n, n * (u16 x, u16 y)
  x = (lon - west) / (east - west) * 65535, y = (north - lat) / (north - south) * 65535

Map data © OpenStreetMap contributors, ODbL.
"""
import json
import math
import struct
import sys

# Greater Munich area (Freising/Dachau … Starnberg, Fürstenfeldbruck … Ebersberg).
SOUTH, WEST, NORTH, EAST = 47.95, 11.15, 48.42, 12.00
KX = 111320 * math.cos(math.radians(48.137))
KY = 111200

# Polygon classes
WATER, PARK, FOREST, FARMLAND = 0, 1, 2, 3
# Line classes
RIVER, STREAM, MOTORWAY, PRIMARY, SECONDARY, TERTIARY, MINOR, RAIL = (
    10, 11, 20, 21, 22, 23, 24, 30)

ROAD = {
    'motorway': MOTORWAY, 'trunk': MOTORWAY,
    'motorway_link': MOTORWAY, 'trunk_link': MOTORWAY,
    'primary': PRIMARY, 'primary_link': PRIMARY,
    'secondary': SECONDARY, 'secondary_link': SECONDARY,
    'tertiary': TERTIARY, 'tertiary_link': TERTIARY,
    'residential': MINOR, 'unclassified': MINOR,
    'living_street': MINOR, 'pedestrian': MINOR,
}

PARK_LEISURE = ('park', 'garden', 'golf_course', 'pitch')
PARK_LANDUSE = ('grass', 'meadow', 'recreation_ground', 'cemetery',
                'allotments', 'village_green')


def area_class(t):
    if t.get('natural') == 'water' or t.get('waterway') == 'riverbank':
        return WATER
    if t.get('landuse') == 'forest' or t.get('natural') in ('wood', 'scrub'):
        return FOREST
    if t.get('landuse') == 'farmland':
        return FARMLAND
    if t.get('leisure') in PARK_LEISURE or t.get('landuse') in PARK_LANDUSE:
        return PARK
    return None


def line_class(t):
    if t.get('highway') in ROAD and t.get('area') != 'yes':
        return ROAD[t['highway']]
    if t.get('railway'):
        return RAIL
    if t.get('waterway') == 'river':
        return RIVER
    if t.get('waterway') in ('canal', 'stream'):
        return STREAM
    return None


def xy(p):
    return ((p['lon'] - WEST) * KX, (NORTH - p['lat']) * KY)


def simplify(pts, tol):
    """Douglas-Peucker on metre coordinates (iterative)."""
    if len(pts) < 3:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    tol2 = tol * tol
    while stack:
        a, b = stack.pop()
        ax, ay = pts[a]
        bx, by = pts[b]
        dx, dy = bx - ax, by - ay
        length2 = dx * dx + dy * dy
        best, bi = -1.0, -1
        for i in range(a + 1, b):
            px, py = pts[i]
            if length2 == 0:
                d = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / length2))
                d = (px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2
            if d > best:
                best, bi = d, i
        if best > tol2:
            keep[bi] = True
            stack += [(a, bi), (bi, b)]
    return [p for p, k in zip(pts, keep) if k]


def area(pts):
    s = 0.0
    for i in range(len(pts)):
        x1, y1 = pts[i - 1]
        x2, y2 = pts[i]
        s += x1 * y2 - x2 * y1
    return abs(s) / 2


def stitch(segments):
    """Joins the way fragments of a multipolygon into closed rings."""
    segs = [list(s) for s in segments if len(s) >= 2]
    rings = []
    while segs:
        ring = segs.pop()
        changed = True
        while ring[0] != ring[-1] and changed:
            changed = False
            for i, s in enumerate(segs):
                if s[0] == ring[-1]:
                    ring += s[1:]
                elif s[-1] == ring[-1]:
                    ring += s[::-1][1:]
                elif s[-1] == ring[0]:
                    ring = s + ring[1:]
                elif s[0] == ring[0]:
                    ring = s[::-1] + ring[1:]
                else:
                    continue
                segs.pop(i)
                changed = True
                break
        if len(ring) >= 4:
            rings.append(ring)
    return rings


def quant(pts):
    out = []
    for x, y in pts:
        lon = x / KX + WEST
        lat = NORTH - y / KY
        qx = round((lon - WEST) / (EAST - WEST) * 65535)
        qy = round((NORTH - lat) / (NORTH - SOUTH) * 65535)
        out.append((min(max(qx, 0), 65535), min(max(qy, 0), 65535)))
    # Drop duplicates created by quantisation.
    return [p for i, p in enumerate(out) if i == 0 or p != out[i - 1]]


def main(srcs, dst):
    elements, seen = [], set()
    for src in srcs:
        with open(src, encoding='utf-8') as f:
            for e in json.load(f)['elements']:
                if (e['type'], e['id']) not in seen:
                    seen.add((e['type'], e['id']))
                    elements.append(e)
    features = []  # (class, [ring])
    for e in elements:
        t = e.get('tags', {})
        if e['type'] == 'way':
            geom = [xy(p) for p in e.get('geometry', []) if p]
            if len(geom) < 2:
                continue
            closed = e['nodes'][0] == e['nodes'][-1]
            ac = area_class(t) if closed else None
            if ac is not None:
                if area(geom) >= 150:
                    features.append((ac, [simplify(geom, 2.5)]))
                continue
            lc = line_class(t)
            if lc is not None:
                features.append((lc, [simplify(geom, 1.5)]))
        elif e['type'] == 'relation':
            ac = area_class(t)
            if ac is None:
                continue
            rings = []
            for role in ('outer', 'inner'):
                segs = [
                    [(round(x, 3), round(y, 3)) for x, y in
                     (xy(p) for p in m['geometry'] if p)]
                    for m in e.get('members', [])
                    if m['type'] == 'way' and m.get('geometry')
                    and (m.get('role') or 'outer') == role
                ]
                rings += [simplify(r, 2.5) for r in stitch(segs) if area(r) >= 150]
            if rings:
                features.append((ac, rings))

    # Draw order: land cover first, then water, then lines by importance.
    order = {FARMLAND: 0, PARK: 1, FOREST: 2, WATER: 3, STREAM: 4, RIVER: 5,
             RAIL: 6, MINOR: 7, TERTIARY: 8, SECONDARY: 9, PRIMARY: 10,
             MOTORWAY: 11}
    features.sort(key=lambda f: order[f[0]])

    out = bytearray(b'MUC1')
    out += struct.pack('<4d', SOUTH, WEST, NORTH, EAST)
    body = bytearray()
    count = npts = 0
    for cls, rings in features:
        rings = [r for r in (quant(r) for r in rings) if len(r) >= 2]
        if not rings:
            continue
        count += 1
        body += struct.pack('<BH', cls, len(rings))
        for r in rings:
            body += struct.pack('<I', len(r))
            body += b''.join(struct.pack('<HH', x, y) for x, y in r)
            npts += len(r)
    out += struct.pack('<I', count) + body
    with open(dst, 'wb') as f:
        f.write(out)
    print(f'{count} features, {npts} points, {len(out) / 1e6:.2f} MB')


if __name__ == '__main__':
    main(sys.argv[1:-1], sys.argv[-1])
