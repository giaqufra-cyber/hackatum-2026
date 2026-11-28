"""Generate cute low-poly tree models (.glb) from tree measurements.

Each species maps to a style (SPECIES_STYLES): a crown layout, two leaf tones,
bark colour, trunk decoration and optional accents (blossoms, fruit, ...).
Crowns are clusters of faceted leaf clumps arranged by the layout and sized
from the real measurements; conifers use tiered cones or dense clumps.

Layouts are written in normalised crown coordinates: a clump
(cx, cy, cz, sx, sy) sits at (cx * R, crown_base + cy * H, cz * R) with radii
(sx * R, sy * H, sx * R), where R is the crown radius and H the crown height.

Trees stand on a small, slightly rugged grass tile with a few flowers (optional).

Units are metres, Y is up, the origin is the base of the trunk (= ground level),
east is +X and north is -Z. Output is flat-shaded (unshared vertices). Polygon density is set
by DETAIL_LEVELS below.
"""

import functools
import json
import math
import random
import struct

# --- Polygon density ---------------------------------------------------------

# Edit these to change how detailed the models are. Leaf clumps dominate the size:
# each clump has 20 * 4^clump_subdivisions triangles (0 -> 20, 1 -> 80, 2 -> 320).
DETAIL_LEVELS = {
    "low": {
        "clump_subdivisions": 0,  # very faceted, gem-like clumps
        "trunk_sides": 5,
        "branch_sides": 3,
        "cone_sides": 6,          # spruce tiers
        "accent_share": 0.5,      # share of blossoms / fruit / berries kept
        "ground_segments": 10,     # grass tile: points around the rim
        "ground_rings": 2,         # grass tile: rings from trunk to rim
    },
    "medium": {
        "clump_subdivisions": 1,
        "trunk_sides": 8,
        "branch_sides": 5,
        "cone_sides": 9,
        "accent_share": 1.0,
        "ground_segments": 16,     # grass tile: points around the rim
        "ground_rings": 3,         # grass tile: rings from trunk to rim
    },
    "high": {
        "clump_subdivisions": 2,  # smooth, rounded clumps
        "trunk_sides": 12,
        "branch_sides": 7,
        "cone_sides": 14,
        "accent_share": 1.0,
        "ground_segments": 24,     # grass tile: points around the rim
        "ground_rings": 4,         # grass tile: rings from trunk to rim
    },
}
DEFAULT_DETAIL = "high"

# --- Ground ------------------------------------------------------------------

GROUND_COLORS = {"grass": "#8cc152", "grass_light": "#a5d16a", "dirt": "#8b6a4a",
                 "flower_stem": "#5a8f3a"}
# Flower petal colour -> centre colour
FLOWER_COLORS = {"#ffffff": "#f9c74f", "#ffd54f": "#e07a2e", "#f48fb1": "#f9c74f",
                 "#c5a3e0": "#f9c74f"}

# --- Species styles ----------------------------------------------------------

DEFAULT_BARK = "#7a5236"

# layout, leaf dark, leaf light, extra options
SPECIES_STYLES = {
    "populus nigra var. italica": ("columnar", "#4f8a3c", "#7bb04f"),
    "populus": ("airy", "#5f9440", "#88b85a"),
    "tilia": ("ovate", "#4e8f3a", "#7cbf55"),
    "acer": ("round", "#3f8f3f", "#6cc05a"),
    "acer pseudoplatanus": ("dome", "#3d8238", "#64ad50"),
    "acer campestre": ("small_round", "#4f8f3c", "#7cb956"),
    "acer japonicum": ("small_round", "#b23f2c", "#e0684a"),
    "acer negundo": ("airy", "#7fb35a", "#a8d27a"),
    "acer saccharinum": ("airy", "#6e9e6a", "#a5c9a0"),
    "platanus": ("dome", "#5d9a3f", "#8cc260", {"bark": "#8f8063", "trunk": "mottled"}),
    "robinia": ("airy", "#7fae3e", "#b0d35c"),
    "aesculus": ("dome", "#3d7a35", "#5fa24a", {"accent": ("candles", "#fff1dc")}),
    "aesculus × carnea": ("dome", "#3d7a35", "#5fa24a", {"accent": ("candles", "#f2a0b4")}),
    "corylus": ("pyramidal", "#3e7d3a", "#62a44d"),
    "fraxinus": ("airy", "#5c9447", "#88bd66"),
    "prunus": ("small_round", "#5a9a48", "#86c066", {"accent": ("blossom", "#f7b4cb")}),
    "carpinus": ("ovate", "#4b8a3e", "#73b35a"),
    "sorbus": ("ovate", "#6f9a64", "#a3c596", {"accent": ("berries", "#e0602f")}),
    "fagus": ("dome", "#3f6f30", "#5f9445"),
    "betula": ("weeping", "#7fbf4f", "#a9d96e", {"bark": "#ece8df", "trunk": "birch"}),
    "liriodendron": ("pyramidal", "#4f9a45", "#7cc565"),
    "pyrus": ("ovate", "#5b9446", "#86bb63", {"accent": ("blossom", "#fbf6ec")}),
    "ginkgo": ("pyramidal", "#a3b43a", "#d0d35a"),
    "gleditsia": ("umbrella", "#8fb34a", "#bcd46a"),
    "quercus": ("oak", "#4d7a32", "#77a34c"),
    "ulmus": ("vase", "#4a8540", "#74ae5b"),
    "magnolia": ("small_round", "#4f8c42", "#77b25e", {"accent": ("blossom", "#f5c2d6")}),
    "malus": ("small_round", "#4f9140", "#7bbb5a", {"accent": ("fruit", "#d8342c")}),
    "ailanthus": ("umbrella", "#6c9a3e", "#97c25d"),
    "picea": ("conifer_tiers", "#2f5e45", "#477d5c"),
    "abies": ("conifer_tiers", "#2e5a4a", "#467a62"),
    "pinus": ("conifer_tiers", "#3b6545", "#55855a"),
    "larix": ("conifer_tiers", "#6b9a4a", "#8fb965"),
    "taxus": ("conifer_dense", "#2c5236", "#3f6e48", {"accent": ("berries", "#d23a3a")}),
    "thuja": ("conifer_dense", "#3f6e3a", "#5a8c4c"),
    "juniperus": ("conifer_dense", "#3d6650", "#57826a"),
    "chamaecyparis": ("conifer_dense", "#3c6a44", "#568a5a"),
    "cupressus": ("conifer_dense", "#355e40", "#4e7d55"),
}
DEFAULT_STYLE = ("round", "#5a9a48", "#84bf62")

# Per layout: (min, max crown height / crown diameter, min, max crown start as share of height)
PROPORTIONS = {
    "round": (0.8, 1.15, 0.2, 0.35),
    "small_round": (0.8, 1.0, 0.25, 0.4),
    "ovate": (1.1, 1.5, 0.15, 0.3),
    "columnar": (2.2, 3.2, 0.06, 0.12),
    "pyramidal": (1.2, 1.7, 0.1, 0.25),
    "airy": (0.75, 1.05, 0.3, 0.45),
    "dome": (0.6, 0.85, 0.2, 0.35),
    "oak": (0.6, 0.85, 0.2, 0.35),
    "vase": (0.8, 1.05, 0.3, 0.42),
    "weeping": (1.1, 1.5, 0.22, 0.35),
    "umbrella": (0.4, 0.6, 0.35, 0.5),
    "conifer_tiers": (1.3, 2.0, 0.06, 0.12),
    "conifer_dense": (1.1, 1.5, 0.08, 0.18),
}
# Layouts whose branches show between the clumps
BRANCHED = {"airy", "vase", "weeping", "umbrella", "oak"}


def species_style(tree_type):
    """(layout, leaf_dark, leaf_light, options) for a botanical name."""
    name = (tree_type or "").strip().lower()
    style = SPECIES_STYLES.get(name) or SPECIES_STYLES.get(name.split(" ")[0]) or DEFAULT_STYLE
    layout, dark, light, *rest = style
    return layout, dark, light, rest[0] if rest else {}


def is_conifer(tree_type):
    return species_style(tree_type)[0].startswith("conifer")


# --- Entry point -------------------------------------------------------------

def build_stylized_glb(tree, detail=DEFAULT_DETAIL, ground=True, weather=None,
                       intensity=0.6, night=False):
    """Return the .glb bytes of a cute low-poly version of `tree`.

    `detail` is a key of DETAIL_LEVELS or a dict with the same keys;
    `ground` adds the grass tile with flowers; `weather` (a weather_scene.KINDS
    value) adds an animated low-poly sky: clouds, sun/moon, rain, snow, fog,
    lightning. `intensity` (0..1) sets how hard it rains or snows.
    """
    q = DETAIL_LEVELS[detail] if isinstance(detail, str) else detail
    layout, dark, light, opts = species_style(tree.type)
    rng = random.Random(tree.id)  # same tree -> same model every time
    d = _dimensions(tree, layout)
    parts = {"bark": [], "bark_detail": [], "leaves_dark": [], "leaves_light": [], "accent": []}

    trunk_top = d["base"] + 0.5 * d["crown_h"]
    r = d["trunk_r"]
    parts["bark"] += _revolve([(0.0, r * 1.4), (0.04 * d["height"], r), (trunk_top, r * 0.55)],
                             q["trunk_sides"])
    _trunk_details(parts["bark_detail"], opts.get("trunk"), d, trunk_top, rng, q)

    if layout == "conifer_tiers":
        _conifer_tiers(parts, d, q)
        clumps = []
    else:
        clumps = _place_clumps(LAYOUTS[layout](rng), d, rng)
        for center, radii, sunny in clumps:
            # Own random stream per clump, so the detail level doesn't change the layout
            clump_rng = random.Random(rng.random())
            parts["leaves_light" if sunny else "leaves_dark"] += _clump(
                center, radii, clump_rng, q["clump_subdivisions"])
        if layout in BRANCHED:
            for center, _, _ in clumps:
                start = (0.0, d["base"] + rng.uniform(0.0, 0.2) * d["crown_h"], 0.0)
                end = tuple(c * 0.85 + s * 0.15 for c, s in zip(center, start))
                parts["bark"] += _tube(start, end, r * 0.45, r * 0.2, q["branch_sides"])

    if "accent" in opts:
        _accents(parts["accent"], opts["accent"][0], clumps, d, rng, q)

    colors = {"bark": opts.get("bark", DEFAULT_BARK), "bark_detail": _bark_detail_color(opts),
              "leaves_dark": dark, "leaves_light": light,
              "accent": opts["accent"][1] if "accent" in opts else "#ffffff", **GROUND_COLORS}
    if ground:
        # Own random stream, so adding the ground doesn't change the tree
        _ground(parts, colors, d, q, random.Random(f"ground-{tree.id}"))
    nodes = []
    if weather:
        from weather_scene import COLORS, weather_nodes  # weather_scene imports this module
        nodes = weather_nodes(d, weather, intensity, night, random.Random(f"weather-{tree.id}"))
        for node in nodes:
            node["parts"] = [(tris, _hex_to_linear(COLORS[name]), name, opts)
                             for tris, name, opts in node["parts"]]
    return _to_glb([(tris, _hex_to_linear(colors[name]), name)
                    for name, tris in parts.items() if tris], nodes)


# --- Dimensions --------------------------------------------------------------

def _dimensions(tree, layout):
    height = tree.height if tree.height and tree.height > 1 else 8.0
    aspect_lo, aspect_hi, base_lo, base_hi = PROPORTIONS[layout]

    base = tree.crown_start_height
    if base is None or not 0 < base < height:
        base = (base_lo + base_hi) / 2 * height
    base = min(max(base, base_lo * height), base_hi * height)
    crown_h = height - base

    crown_r, lean = None, (0.0, 0.0)
    slices = _crown_slices(tree, base)
    if slices:
        crown_r = max(sum(r) / len(r) for _, r in slices)
        lean = _lean(slices)
    if not crown_r and tree.crown_diameter_max:
        crown_r = tree.crown_diameter_max / 2
    if not crown_r:
        crown_r = crown_h / 2
    # Clamp to the layout's cute proportions
    crown_r = min(max(2 * crown_r, crown_h / aspect_hi), crown_h / aspect_lo) / 2

    trunk_r = tree.dbh * 0.75 if tree.dbh else 0.15 * crown_r
    trunk_r = min(max(trunk_r, 0.1 * crown_r), 0.2 * crown_r)
    if layout == "weeping":
        trunk_r *= 0.7
    return {"height": height, "base": base, "crown_h": crown_h, "crown_r": crown_r,
            "trunk_r": trunk_r, "lean": lean}


def _crown_slices(tree, crown_base):
    """Profile slices inside the crown as [(height_m, [radius per azimuth])]."""
    p = tree.crown_profile
    if not p:
        return []
    return [(h, [r or 0.0 for r in radii])
            for h, radii in zip(p["heights_m"], p["radii_m"])
            if h >= crown_base and any(radii)]


def _lean(slices):
    """Horizontal crown lean (x, z) as a share of the crown radius, from the profile."""
    n = len(slices[0][1])
    widest = [max(r[i] for _, r in slices) for i in range(n)]
    mean = sum(widest) / n
    if not mean:
        return 0.0, 0.0
    x = sum((w / mean - 1) * math.cos(2 * math.pi * i / n) for i, w in enumerate(widest)) / n
    z = -sum((w / mean - 1) * math.sin(2 * math.pi * i / n) for i, w in enumerate(widest)) / n
    length = math.hypot(x, z)
    scale = min(length, 0.15) / length if length else 0
    return x * scale, z * scale


# --- Crown layouts -----------------------------------------------------------

def _ring(rng, n, cy, dist, sx, sy, jitter=0.08):
    phase = rng.uniform(0, 2 * math.pi)
    out = []
    for k in range(n):
        a = phase + 2 * math.pi * k / n + rng.uniform(-0.25, 0.25)
        dd = dist * rng.uniform(1 - jitter, 1 + jitter)
        out.append((dd * math.cos(a), cy + rng.uniform(-0.03, 0.03), dd * math.sin(a),
                    sx * rng.uniform(0.9, 1.1), sy * rng.uniform(0.9, 1.1)))
    return out


def _layout_round(rng):
    return ([(0, 0.45, 0, 0.72, 0.42)] + _ring(rng, 6, 0.42, 0.52, 0.42, 0.22)
            + _ring(rng, 4, 0.7, 0.36, 0.38, 0.2) + [(0, 0.84, 0, 0.34, 0.16)])


def _layout_ovate(rng):
    # Egg/heart shape with a softly pointed top
    return ([(0, 0.4, 0, 0.75, 0.38)] + _ring(rng, 6, 0.33, 0.5, 0.42, 0.18)
            + _ring(rng, 5, 0.6, 0.4, 0.38, 0.18) + _ring(rng, 3, 0.78, 0.22, 0.3, 0.13)
            + [(0, 0.9, 0, 0.2, 0.1)])


def _layout_columnar(rng):
    clumps = []
    for i in range(7):
        cy = 0.08 + i * 0.14
        sx = 0.95 * (1 - abs(cy - 0.42) * 0.95)
        clumps.append((rng.uniform(-0.08, 0.08), cy, rng.uniform(-0.08, 0.08), sx, 0.12))
    return clumps


def _layout_pyramidal(rng):
    clumps = []
    for i, cy in enumerate([0.14, 0.33, 0.52, 0.69, 0.83]):
        w = 1 - cy * 0.85
        clumps.append((0, cy, 0, w * 0.62, 0.12))
        clumps += _ring(rng, 5 - i // 2, cy, w * 0.55, w * 0.45, 0.1)
    return clumps + [(0, 0.95, 0, 0.12, 0.05)]


def _layout_airy(rng):
    clumps = []
    for _ in range(rng.randint(5, 7)):
        a = rng.uniform(0, 2 * math.pi)
        dist = rng.uniform(0.35, 0.62)
        clumps.append((dist * math.cos(a), rng.uniform(0.3, 0.72), dist * math.sin(a),
                       rng.uniform(0.3, 0.4), rng.uniform(0.14, 0.2)))
    return clumps + [(0, 0.8, 0, 0.34, 0.18)]


def _layout_dome(rng):
    return ([(0, 0.48, 0, 0.8, 0.45)] + _ring(rng, 7, 0.36, 0.6, 0.42, 0.28)
            + _ring(rng, 5, 0.66, 0.4, 0.42, 0.24) + [(0, 0.84, 0, 0.4, 0.16)])


def _layout_oak(rng):
    # Broad and irregular: a dome of uneven, separated clumps
    return ([(0, 0.5, 0, 0.55, 0.35)] + _ring(rng, 6, 0.42, 0.62, 0.38, 0.3, jitter=0.2)
            + _ring(rng, 4, 0.72, 0.4, 0.36, 0.22, jitter=0.2))


def _layout_vase(rng):
    return ([(0, 0.5, 0, 0.42, 0.28)] + _ring(rng, 5, 0.6, 0.6, 0.38, 0.24)
            + _ring(rng, 4, 0.82, 0.36, 0.34, 0.16))


def _layout_weeping(rng):
    # Light and loose, with small hanging clumps around a slim core
    return ([(0, 0.55, 0, 0.5, 0.36)] + _ring(rng, 7, 0.45, 0.52, 0.26, 0.2, jitter=0.15)
            + _ring(rng, 4, 0.72, 0.32, 0.26, 0.16) + [(0, 0.88, 0, 0.22, 0.12)])


def _layout_umbrella(rng):
    return [(0, 0.62, 0, 0.6, 0.36)] + _ring(rng, 6, 0.52, 0.62, 0.42, 0.32)


def _layout_conifer_dense(rng):
    return ([(0, 0.42, 0, 0.8, 0.42)] + _ring(rng, 6, 0.32, 0.5, 0.45, 0.22)
            + _ring(rng, 4, 0.62, 0.36, 0.4, 0.2) + [(0, 0.84, 0, 0.3, 0.16)])


LAYOUTS = {
    "round": _layout_round, "small_round": _layout_round, "ovate": _layout_ovate,
    "columnar": _layout_columnar, "pyramidal": _layout_pyramidal, "airy": _layout_airy,
    "dome": _layout_dome, "oak": _layout_oak, "vase": _layout_vase, "weeping": _layout_weeping,
    "umbrella": _layout_umbrella, "conifer_dense": _layout_conifer_dense,
}


def _place_clumps(layout, d, rng):
    """Turn normalised clumps into ((x, y, z), (rx, ry, rz), sunny) in metres."""
    R, H, lx, lz = d["crown_r"], d["crown_h"], *d["lean"]
    placed = []
    for cx, cy, cz, sx, sy in layout:
        center = ((cx + lx * cy) * R, d["base"] + cy * H, (cz + lz * cy) * R)
        sunny = cy > 0.55 if rng.random() > 0.15 else cy <= 0.55
        placed.append((center, (sx * R, sy * H, sx * R), sunny))
    return placed


def _conifer_tiers(parts, d, q):
    """Five stacked cones with a drooping lip, plus a pointy top."""
    R, H, base = d["crown_r"], d["crown_h"], d["base"]
    tiers = 5
    for i in range(tiers):
        t0 = i / (tiers + 0.6)
        y0 = base + t0 * H
        r = R * (1 - t0 * 0.85)
        h = H * 0.34
        lip = h * 0.12
        name = "leaves_light" if i % 2 else "leaves_dark"
        sides = q["cone_sides"]
        parts[name] += _revolve([(y0 + lip, r * 0.75), (y0, r), (y0 + h, 0.0)], sides,
                                angle_offset=i * math.pi / sides)
    parts["leaves_light"] += _revolve([(base + H * 0.82, R * 0.12), (base + H, 0.0)],
                                      max(4, q["cone_sides"] * 2 // 3))


# --- Ground ------------------------------------------------------------------

def _ground(parts, colors, d, q, rng):
    """Rugged low-poly grass tile around the trunk, with an earthy rim and a few flowers."""
    size = max(1.3 * d["crown_r"], 6 * d["trunk_r"])
    bump = 0.035 * size
    thickness = 0.1 * size
    segments, rings = q["ground_segments"], q["ground_rings"]
    for name in ("grass", "grass_light", "dirt", "flower_stem"):
        parts.setdefault(name, [])

    def ring_points(radius, y_of, offset):
        pts = []
        for k in range(segments):
            a = offset + 2 * math.pi * k / segments + rng.uniform(-0.15, 0.15) * 2 * math.pi / segments
            rr = radius * rng.uniform(0.95, 1.05)
            pts.append((rr * math.cos(a), y_of(rr), -rr * math.sin(a)))
        return pts

    # Top: rings of points; height wobble grows with distance so the trunk base stays flat
    center = (0.0, 0.0, 0.0)
    top = [ring_points(size * i / rings,
                       lambda rr: rng.uniform(-1, 1) * bump * min(1.0, rr / size),
                       (i % 2) * math.pi / segments)
           for i in range(1, rings + 1)]
    tris = [(center, top[0][k], top[0][(k + 1) % segments]) for k in range(segments)]
    for lo, hi in zip(top, top[1:]):
        for k in range(segments):
            k1 = (k + 1) % segments
            tris += [(lo[k], hi[k], hi[k1]), (lo[k], hi[k1], lo[k1])]
    for tri in tris:
        parts["grass_light" if rng.random() < 0.3 else "grass"].append(_facing(tri, (0, 1, 0)))

    # Earthy rim, slightly tapered towards the bottom
    rim = top[-1]
    bottom = [(x * 0.9, -thickness, z * 0.9) for x, _, z in rim]
    for k in range(segments):
        k1 = (k + 1) % segments
        for tri in ((bottom[k], bottom[k1], rim[k1]), (bottom[k], rim[k1], rim[k])):
            out = tuple(sum(v[i] for v in tri) / 3 for i in (0, 1, 2))
            parts["dirt"].append(_facing(tri, (out[0], 0, out[2])))
        parts["dirt"].append(_facing(((0, -thickness, 0), bottom[k], bottom[k1]), (0, -1, 0)))

    # A few flowers on short stems
    petal_size = 0.06 * size
    for _ in range(rng.randint(4, 9)):
        a = rng.uniform(0, 2 * math.pi)
        dist = rng.uniform(0.35, 0.82) * size
        x, z = dist * math.cos(a), -dist * math.sin(a)
        head_y = bump + rng.uniform(0.6, 1.4) * petal_size
        parts["flower_stem"] += _tube((x, -bump, z), (x, head_y, z), petal_size * 0.12,
                                      petal_size * 0.1, 3)
        petal = rng.choice(list(FLOWER_COLORS))
        for color, part_y, radii in ((petal, head_y, (petal_size, petal_size * 0.35, petal_size)),
                                     (FLOWER_COLORS[petal], head_y + petal_size * 0.25,
                                      (petal_size * 0.4,) * 3)):
            name = f"flower_{color.lstrip('#')}"
            colors[name] = color
            parts.setdefault(name, []).extend(_octahedron((x, part_y, z), radii))


def _facing(tri, direction):
    """tri, flipped if needed so its normal points along `direction`."""
    n = _normal(tri)
    if n is not None and sum(a * b for a, b in zip(n, direction)) < 0:
        return tri[0], tri[2], tri[1]
    return tri


# --- Details -----------------------------------------------------------------

def _trunk_details(out, kind, d, trunk_top, rng, q):
    r, h = d["trunk_r"], d["height"]

    def radius_at(y):  # matches the trunk profile in build_stylized_glb
        return r + (r * 0.55 - r) * max(0.0, y - 0.04 * h) / (trunk_top - 0.04 * h)

    if kind == "birch":  # dark horizontal bands
        for _ in range(7):
            y = rng.uniform(0.06 * h, d["base"] + 0.1 * d["crown_h"])
            rr = radius_at(y) * 1.04
            out += _revolve([(y, rr), (y + rng.uniform(0.01, 0.03) * h, rr)], q["trunk_sides"])
    elif kind == "mottled":  # pale bark patches
        for _ in range(9):
            y = rng.uniform(0.06 * h, d["base"])
            a = rng.uniform(0, 2 * math.pi)
            rr = radius_at(y)
            center = (rr * math.cos(a), y, -rr * math.sin(a))
            out += _octahedron(center, (r * 0.35, r * 0.5, r * 0.35))


def _bark_detail_color(opts):
    return {"birch": "#2f2a26", "mottled": "#ddd3ad"}.get(opts.get("trunk"), DEFAULT_BARK)


def _accents(out, kind, clumps, d, rng, q):
    R = d["crown_r"]
    if not clumps:
        return
    count, size = {"blossom": (60, 0.1), "candles": (18, 0.07),
                   "fruit": (14, 0.09), "berries": (24, 0.05)}[kind]
    weights = [radii[0] for _, radii, _ in clumps]
    s = size * R
    for _ in range(round(count * q["accent_share"])):
        p = _accent_spot(kind, clumps, weights, s, rng)
        if p is None:
            continue
        if kind == "candles":  # soft flower cluster: three stacked, shrinking blobs
            blob_rng = random.Random(rng.random())
            for scale, rise in CANDLE_BLOBS:
                out += _clump((p[0], p[1] + rise * s, p[2]), (s * scale,) * 3, blob_rng, 0)
        elif kind == "blossom":
            out += _octahedron(p, (s, s * 0.6, s))
        else:
            out += _octahedron(p, (s, s, s))


# Horse chestnut flower cluster: (blob radius, height above the base) in accent sizes
CANDLE_BLOBS = ((1.0, 0.0), (0.75, 0.8), (0.5, 1.4))


def _accent_spot(kind, clumps, weights, size, rng, attempts=30):
    """A point on a clump's surface where an accent stays fully visible, or None.

    Spots covered by a neighbouring clump are rejected; otherwise only the
    accent's tip would poke through that clump as a stray triangle.
    """
    for _ in range(attempts):
        home = rng.choices(clumps, weights)[0]
        center, radii, _ = home
        while True:  # random direction, mostly on the upper/outer side
            v = [rng.gauss(0, 1) for _ in range(3)]
            n = math.sqrt(sum(c * c for c in v))
            v = [c / n for c in v]
            if v[1] > (0.25 if kind == "candles" else -0.2):
                break
        p = tuple(c + rr * vv * 1.02 for c, rr, vv in zip(center, radii, v))
        tips = [p, (p[0], p[1] + CANDLE_BLOBS[-1][1] * size, p[2])] if kind == "candles" else [p]
        others = [c for c in clumps if c is not home]
        if not any(_near_clump(t, c, r, size) for t in tips for c, r, _ in others):
            return p
    return None


def _near_clump(point, center, radii, margin):
    """Whether point is inside the clump grown by its wobble (7 %) plus margin."""
    return sum(((a - c) / (r * 1.07 + margin)) ** 2 for a, c, r in zip(point, center, radii)) < 1


# --- Geometry ----------------------------------------------------------------

def _revolve(profile, segments, origin=(0.0, 0.0, 0.0), angle_offset=0.0):
    """Revolve [(y, radius)] (bottom to top) around a vertical axis into triangles."""
    ox, _, oz = origin
    return _revolve_frame(profile, segments, (ox, 0.0, oz), (0, 1, 0), (1, 0, 0), (0, 0, -1),
                          angle_offset)


def _tube(p0, p1, r0, r1, segments):
    """Tapered cylinder from p0 to p1."""
    axis = [b - a for a, b in zip(p0, p1)]
    length = math.sqrt(sum(c * c for c in axis))
    axis = [c / length for c in axis]
    helper = (0, 0, 1) if abs(axis[2]) < 0.9 else (1, 0, 0)
    u = _normalize(_cross(helper, axis))
    w = _cross(axis, u)  # u x w = axis keeps the winding outward
    return _revolve_frame([(0.0, r0), (length, r1)], segments, p0, axis, u, w)


def _revolve_frame(profile, segments, origin, axis, u, w, angle_offset=0.0):
    def point(t, r, a):
        ca, sa = math.cos(a), math.sin(a)
        return tuple(o + t * ax + r * (ca * uu + sa * ww)
                     for o, ax, uu, ww in zip(origin, axis, u, w))

    angles = [angle_offset + 2 * math.pi * k / segments for k in range(segments)]
    rings = [[point(t, r, a) for a in angles] for t, r in profile]
    tris = []
    if profile[0][1] > 0:  # bottom cap
        c = point(profile[0][0], 0, 0)
        tris += [(c, rings[0][(k + 1) % segments], rings[0][k]) for k in range(segments)]
    for lo, hi in zip(rings, rings[1:]):
        for k in range(segments):
            k1 = (k + 1) % segments
            tris += [(lo[k], lo[k1], hi[k1]), (lo[k], hi[k1], hi[k])]
    if profile[-1][1] > 0:  # top cap
        c = point(profile[-1][0], 0, 0)
        tris += [(c, rings[-1][k], rings[-1][(k + 1) % segments]) for k in range(segments)]
    return [t for t in tris if _normal(t) is not None]


@functools.lru_cache(maxsize=None)
def _icosphere(subdivisions):
    """Unit icosphere with 20 * 4^subdivisions faces as (vertices, outward faces)."""
    p = (1 + math.sqrt(5)) / 2
    verts = [_normalize(v) for v in [(-1, p, 0), (1, p, 0), (-1, -p, 0), (1, -p, 0),
                                     (0, -1, p), (0, 1, p), (0, -1, -p), (0, 1, -p),
                                     (p, 0, -1), (p, 0, 1), (-p, 0, -1), (-p, 0, 1)]]
    faces = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4),
             (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8),
             (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    cache = {}

    def mid(a, b):
        key = (min(a, b), max(a, b))
        if key not in cache:
            verts.append(_normalize([(x + y) / 2 for x, y in zip(verts[a], verts[b])]))
            cache[key] = len(verts) - 1
        return cache[key]

    for _ in range(subdivisions):
        sub = []
        for a, b, c in faces:
            ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
            sub += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        faces = sub
    # Make every face wind outward
    out = []
    for f in faces:
        tri = [verts[i] for i in f]
        centroid = [sum(c) / 3 for c in zip(*tri)]
        n = _normal(tri)
        out.append(f if sum(a * b for a, b in zip(n, centroid)) > 0 else (f[0], f[2], f[1]))
    return verts, out

def _clump(center, radii, rng, subdivisions):
    """A faceted, slightly wobbly leaf clump (an icosphere stretched to an ellipsoid)."""
    verts, faces = _icosphere(subdivisions)
    turn = rng.uniform(0, 2 * math.pi)
    ct, st = math.cos(turn), math.sin(turn)
    placed = []
    for x, y, z in verts:
        k = 1 + rng.uniform(-0.07, 0.07)
        x, z = x * ct - z * st, x * st + z * ct
        placed.append(tuple(c + r * v * k for c, r, v in zip(center, radii, (x, y, z))))
    return [tuple(placed[i] for i in f) for f in faces]


def _octahedron(center, radii):
    cx, cy, cz = center
    rx, ry, rz = radii
    px, nx = (cx + rx, cy, cz), (cx - rx, cy, cz)
    py, ny = (cx, cy + ry, cz), (cx, cy - ry, cz)
    pz, nz = (cx, cy, cz + rz), (cx, cy, cz - rz)
    return [(px, py, pz), (pz, py, nx), (nx, py, nz), (nz, py, px),
            (pz, ny, px), (nx, ny, pz), (nz, ny, nx), (px, ny, nz)]


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _normalize(v):
    n = math.sqrt(sum(c * c for c in v))
    return tuple(c / n for c in v)


def _normal(tri):
    a, b, c = tri
    n = _cross([y - x for x, y in zip(a, b)], [y - x for x, y in zip(a, c)])
    length = math.sqrt(sum(x * x for x in n))
    return None if length < 1e-9 else tuple(x / length for x in n)


def _hex_to_linear(color):
    return tuple((int(color[i:i + 2], 16) / 255) ** 2.2 for i in (1, 3, 5))


# --- glTF binary -------------------------------------------------------------

def _to_glb(parts, extra_nodes=()):
    """parts: [(triangles, linear rgb, name)] -> .glb bytes, one material per part.

    extra_nodes: [{"name", "parts": [(triangles, linear rgb, name, opts)],
    "translation"?, "animation"?}] become own nodes next to the tree; opts may
    set "emissive" (0..1 glow) and "alpha" (< 1 is see-through). Each
    animation is {"path", "interpolation", "times", "values"}; all of them are
    joined into one looping glTF animation.
    """
    gltf = {"asset": {"version": "2.0", "generator": "tree-api stylize.py"},
            "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": "tree"}],
            "meshes": [{"primitives": []}], "materials": [], "accessors": [], "bufferViews": []}
    blob = bytearray()

    def add_view(data, target=34962, **accessor):
        view = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)}
        if target:
            view["target"] = target
        gltf["bufferViews"].append(view)
        blob.extend(data)
        gltf["accessors"].append({"bufferView": len(gltf["bufferViews"]) - 1,
                                  "componentType": 5126, **accessor})
        return len(gltf["accessors"]) - 1

    def add_primitive(mesh, tris, color, name, opts=None):
        opts = opts or {}
        positions = [v for tri in tris for v in tri]
        normals = [n for tri in tris for n in [_normal(tri)] * 3]
        pos_acc = add_view(struct.pack(f"<{len(positions) * 3}f", *(c for v in positions for c in v)),
                           type="VEC3", count=len(positions),
                           min=[min(v[i] for v in positions) for i in range(3)],
                           max=[max(v[i] for v in positions) for i in range(3)])
        nrm_acc = add_view(struct.pack(f"<{len(normals) * 3}f", *(c for n in normals for c in n)),
                           type="VEC3", count=len(normals))
        alpha = opts.get("alpha", 1.0)
        material = {"name": name, "pbrMetallicRoughness": {
            "baseColorFactor": [*color, alpha], "metallicFactor": 0.0, "roughnessFactor": 0.9}}
        if opts.get("emissive"):
            material["emissiveFactor"] = [c * opts["emissive"] for c in color]
        if alpha < 1:
            material["alphaMode"] = "BLEND"
            material["doubleSided"] = True
        gltf["materials"].append(material)
        mesh["primitives"].append({
            "attributes": {"POSITION": pos_acc, "NORMAL": nrm_acc},
            "material": len(gltf["materials"]) - 1})

    for tris, color, name in parts:
        add_primitive(gltf["meshes"][0], tris, color, name)

    samplers, channels = [], []
    for spec in extra_nodes:
        mesh = {"primitives": []}
        for tris, color, name, opts in spec["parts"]:
            if tris:
                add_primitive(mesh, tris, color, name, opts)
        if not mesh["primitives"]:
            continue
        gltf["meshes"].append(mesh)
        node = {"mesh": len(gltf["meshes"]) - 1, "name": spec["name"]}
        if "translation" in spec:
            node["translation"] = list(spec["translation"])
        gltf["nodes"].append(node)
        node_index = len(gltf["nodes"]) - 1
        gltf["scenes"][0]["nodes"].append(node_index)
        anim = spec.get("animation")
        if anim:
            times, values = anim["times"], anim["values"]
            t_acc = add_view(struct.pack(f"<{len(times)}f", *times), target=None,
                             type="SCALAR", count=len(times), min=[min(times)], max=[max(times)])
            width = len(values[0])
            v_acc = add_view(struct.pack(f"<{len(values) * width}f", *(c for v in values for c in v)),
                             target=None, type=f"VEC{width}", count=len(values))
            samplers.append({"input": t_acc, "output": v_acc, "interpolation": anim["interpolation"]})
            channels.append({"sampler": len(samplers) - 1,
                             "target": {"node": node_index, "path": anim["path"]}})
    if channels:
        gltf["animations"] = [{"name": "weather", "samplers": samplers, "channels": channels}]

    gltf["buffers"] = [{"byteLength": len(blob)}]
    json_chunk = json.dumps(gltf, separators=(",", ":")).encode()
    json_chunk += b" " * (-len(json_chunk) % 4)
    blob.extend(b"\0" * (-len(blob) % 4))
    total = 12 + 8 + len(json_chunk) + 8 + len(blob)
    return (struct.pack("<4sII", b"glTF", 2, total)
            + struct.pack("<I4s", len(json_chunk), b"JSON") + json_chunk
            + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))
