"""Partner shops around Munich (made up, for the demo): bakeries, cafés and
kiosks where people prepay a Brezn, a coffee, a water or a beer for whoever
comes to a tree next.

A thing gift needs a partner shop within 300 m of its tree (the app's
`partnerRadiusM`), so the shops are placed from the trees: wherever a city
tree has no shop near it yet, one opens between it and its nearest neighbour
without a shop (so both have it in reach), or next to it. Garching gets two
StuCafés on the TUM campus instead. The catalogue follows from the trees, so
it is the same every time; a shop's id comes from the tree it opened for.

`GET /shops` lists them. The app's own 20 pilot shops (s1…s20, around
Maxvorstadt) come on top.
"""

import math
import random
from functools import lru_cache

from flask import Blueprint

from db import Tree, db, haversine_m

bp = Blueprint("shops", __name__)

REACH_M = 270  # a bit inside the app's 300 m, so GPS jitter doesn't matter

ITEMS = {
    "bakery": ["brezn", "coffee"],
    "cafe": ["coffee", "water", "brezn"],
    "kiosk": ["water", "beer", "brezn"],
}
NAMES = {
    "bakery": ("Bäckerei", ["Sonnenkorn", "Brezenglück", "Roggenmühle", "Hefezopf", "Kornfeld",
                            "Backhäusl", "Mohnblume", "Laugenstern", "Dinkelstube", "Goldkruste",
                            "Semmelbrösl", "Zimtschnecke"]),
    "cafe": ("Café", ["Ahorn", "Lindenblüte", "Kastanie", "Morgenrot", "Isarblick", "Gartenzwerg",
                      "Milchschaum", "Herbstlaub", "Bohne & Blatt", "Wolkenlos", "Sonnendeck",
                      "Feierabend", "Kaffeehaferl"]),
    "kiosk": ("Kiosk", ["Am Eck", "Zum Gscheiten", "Blaue Tür", "Isarperle", "Glücksgriff",
                        "Rund um die Uhr", "Zur Laterne", "Am Brunnen", "Feierabendl",
                        "Stadtlicht"]),
}
KINDS = ["bakery", "cafe", "kiosk"]

# On the TUM campus in Garching
STUCAFES = [
    {"id": "stucafe-mensa", "name": "StuCafé Mensa Garching", "kind": "cafe",
     "address": "Lichtenbergstr. 2, Garching (TUM campus)", "lat": 48.26830, "lon": 11.67290},
    {"id": "stucafe-mw", "name": "StuCafé Maschinenwesen", "kind": "cafe",
     "address": "Boltzmannstr. 15, Garching (TUM campus)", "lat": 48.26540, "lon": 11.66960},
]


def _in_garching(tree):
    """Garching has the StuCafés instead of generated shops."""
    return "Garching" in (tree.neighborhood or "")


def _offset(lat, lon, east_m, north_m):
    return lat + north_m / 111200, lon + east_m / (111320 * math.cos(math.radians(lat)))


def _shop(tree, lat, lon):
    rng = random.Random(f"shop-{tree.id}")
    kind = rng.choice(KINDS)
    prefix, names = NAMES[kind]
    return {"id": f"c{tree.id}", "name": f"{prefix} {rng.choice(names)}", "kind": kind,
            "address": tree.neighborhood or "München", "lat": round(lat, 6),
            "lon": round(lon, 6)}


def catalogue():
    """All partner shops: generated for the city trees, plus the StuCafés.
    Worked out again only when the trees change."""
    count, last = db.session.query(db.func.count(Tree.id), db.func.max(Tree.id)).one()
    return _catalogue(count, last)


@lru_cache(maxsize=1)
def _catalogue(_count, _last):
    trees = [t for t in Tree.query.order_by(Tree.id)
             if t.latitude is not None and t.longitude is not None
             and not _in_garching(t)]
    # A coarse grid (~1 km cells) for quick neighbour lookups
    cells = {}
    for t in trees:
        cells.setdefault((round(t.latitude * 100), round(t.longitude * 70)), []).append(t)

    def around(lat, lon):
        y, x = round(lat * 100), round(lon * 70)
        return [u for dy in (-1, 0, 1) for dx in (-1, 0, 1) for u in cells.get((y + dy, x + dx), [])]

    covered, shops = set(), []
    for t in trees:
        if t.id in covered:
            continue
        pair = min((u for u in around(t.latitude, t.longitude)
                    if u.id != t.id and u.id not in covered
                    and haversine_m(t.latitude, t.longitude, u.latitude, u.longitude)
                    <= 2 * REACH_M - 20),
                   key=lambda u: haversine_m(t.latitude, t.longitude, u.latitude, u.longitude),
                   default=None)
        if pair is not None:
            lat, lon = (t.latitude + pair.latitude) / 2, (t.longitude + pair.longitude) / 2
        else:
            # Just across the street from it
            angle = random.Random(f"spot-{t.id}").uniform(0, math.tau)
            lat, lon = _offset(t.latitude, t.longitude, 70 * math.cos(angle), 70 * math.sin(angle))
        shops.append(_shop(t, lat, lon))
        for u in around(lat, lon):
            if haversine_m(lat, lon, u.latitude, u.longitude) <= REACH_M:
                covered.add(u.id)
    return [{**s, "items": ITEMS[s["kind"]]} for s in STUCAFES + shops]


def nearest(lat, lon):
    """The partner shop nearest to a point and its distance in metres."""
    return min(((s, haversine_m(lat, lon, s["lat"], s["lon"])) for s in catalogue()),
               key=lambda pair: pair[1])


@bp.get("/shops")
def list_shops():
    return catalogue()
