"""Generate cute low-poly tree models (.glb) from tree measurements.

Each species maps to a style (SPECIES_STYLES): a crown layout, two leaf tones,
bark colour, trunk decoration and optional accents (blossoms, fruit, ...).
Crowns are clusters of faceted leaf clumps arranged by the layout and sized
from the real measurements; conifers use tiered cones or dense clumps.

Layouts are written in normalised crown coordinates: a clump
(cx, cy, cz, sx, sy) sits at (cx * R, crown_base + cy * H, cz * R) with radii
(sx * R, sy * H, sx * R), where R is the crown radius and H the crown height.

Seasonal foliage and branches share the same tree silhouette. The optional
ground tile has spring wildflowers or a layer of winter snow.

Units are metres, Y is up, the origin is the base of the trunk (= ground level),
east is +X and north is -Z. Output is flat-shaded (unshared vertices). Polygon density is set
by DETAIL_LEVELS below.
"""

import functools
import json
import math
import random
import struct
from datetime import datetime
from zoneinfo import ZoneInfo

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
SEASONS = ("spring", "summer", "autumn", "winter")
FESTIVAL_SEASONS = {"christmas": "winter", "easter": "spring",
                    "oktoberfest": "autumn", "halloween": "autumn", "silvester": "winter"}
MODEL_MODES = (*SEASONS, *FESTIVAL_SEASONS)
MUNICH = ZoneInfo("Europe/Berlin")


def resolve_season(mode=None, *, now=None):
    """Use the requested season, or Munich's current meteorological season."""
    if mode is not None:
        if mode not in SEASONS:
            raise ValueError(f"mode must be one of: {', '.join(SEASONS)}")
        return mode
    month = (datetime.now(MUNICH) if now is None else now.astimezone(MUNICH)).month
    return SEASONS[(month // 3 - 1) % len(SEASONS)]


def resolve_mode(mode=None):
    """Use a requested model style, or the current season for automatic mode."""
    if mode is None:
        return resolve_season()
    if mode not in MODEL_MODES:
        raise ValueError(f"mode must be one of: {', '.join(MODEL_MODES)}")
    return mode


def base_season(mode):
    return FESTIVAL_SEASONS.get(mode, mode)

# --- Ground ------------------------------------------------------------------

GROUND_COLORS = {"grass": "#8cc152", "grass_light": "#a5d16a", "dirt": "#8b6a4a",
                 "flower_stem": "#5a8f3a"}
# Flower petal colour -> centre colour
FLOWER_COLORS = {"#ffffff": "#f9c74f", "#ffd54f": "#e07a2e", "#f48fb1": "#f9c74f",
                 "#c5a3e0": "#f9c74f"}
SNOW_GROUND_COLORS = {"ground_snow": "#f6faff", "ground_snow_shadow": "#d2e3ef"}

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
AUTUMN_PALETTES = {
    "acer": ("#a33323", "#f5953f"),
    "aesculus": ("#9b582f", "#db9d55"),
    "betula": ("#bd8527", "#f7d66a"),
    "fagus": ("#9d4227", "#d58a48"),
    "ginkgo": ("#d09926", "#ffe163"),
    "larix": ("#b9862c", "#efc854"),
    "quercus": ("#92462b", "#cb8b4b"),
    "sorbus": ("#a43d35", "#e17d41"),
    "tilia": ("#ba8c2b", "#e9bd57"),
}
SPRING_BLOSSOMS = {"malus": ("blossom", "#ffcad8"), "robinia": ("blossom", "#fff4de")}
AUTUMN_ACCENTS = {"fruit", "berries"}


def species_style(tree_type):
    """(layout, leaf_dark, leaf_light, options) for a botanical name."""
    name = (tree_type or "").strip().lower()
    style = SPECIES_STYLES.get(name) or SPECIES_STYLES.get(name.split(" ")[0]) or DEFAULT_STYLE
    layout, dark, light, *rest = style
    return layout, dark, light, rest[0] if rest else {}


def is_conifer(tree_type):
    return species_style(tree_type)[0].startswith("conifer")


# --- Entry point -------------------------------------------------------------

def build_stylized_glb(tree, detail=DEFAULT_DETAIL, ground=True, *, mode=None, season=None,
                       weather=None, intensity=0.6, night=False, time=None, envelopes=0,
                       gifts=()):
    """Return the .glb bytes of a cute low-poly version of `tree`.

    `detail` is a key of DETAIL_LEVELS or a dict with the same keys;
    `ground` adds the ground tile. `mode` selects a season or festival.
    `weather` (a weather_scene.KINDS value) adds an animated low-poly sky:
    clouds, sun or moon, rain, snow, fog, lightning; `intensity` (0..1) sets
    how hard it rains or snows; `time` (weather_scene.TIMES) shows a low
    morning or evening sun, or a moon and stars at night (`night=True` is
    short for time="night"). `envelopes` (0..3) pins that many envelopes to
    the trunk, for unread messages.
    `gifts` (item names like "brezn", oldest first) hang low-poly versions of
    the gifts waiting on the tree from its crown.
    """
    q = DETAIL_LEVELS[detail] if isinstance(detail, str) else detail
    if season is not None and mode is not None:
        raise ValueError("Choose either mode or season")
    mode = resolve_mode(mode) if season is None else resolve_season(season)
    season = base_season(mode)
    layout, dark, light, opts = species_style(tree.type)
    genus = ((tree.type or "").strip().lower().split() or [""])[0]
    evergreen = layout.startswith("conifer") and genus != "larix"
    bare = season == "winter" and not evergreen and mode != "christmas"
    seed = getattr(tree, "tree_code", None) or tree.id
    rng = random.Random(seed)
    d = _dimensions(tree, layout)
    parts = {"bark": [], "bark_detail": [], "leaves_dark": [], "leaves_light": [],
             "accent": [], "snow": []}

    trunk_top = d["base"] + 0.5 * d["crown_h"]
    r = d["trunk_r"]
    parts["bark"] += _revolve([(0.0, r * 1.4), (0.04 * d["height"], r), (trunk_top, r * 0.55)],
                             q["trunk_sides"])
    _trunk_details(parts["bark_detail"], opts.get("trunk"), d, trunk_top, rng, q)

    if layout == "conifer_tiers" and not bare:
        _conifer_tiers(parts, d, q, snowy=season == "winter")
        clumps = []
    else:
        crown_layout = "pyramidal" if layout == "conifer_tiers" else layout
        clumps = _place_clumps(LAYOUTS[crown_layout](rng), d, rng)
    if bare:
        _winter_branches(parts, clumps, d, q, rng, trunk_top, layout)
    else:
        scale = 0.82 if season == "spring" and not evergreen else 1.0
        clumps = [(center, tuple(radius * scale for radius in radii), sunny)
                  for center, radii, sunny in clumps]
        for center, radii, sunny in clumps:
            # Own random stream per clump, so the detail level doesn't change the layout
            clump_rng = random.Random(rng.random())
            parts["leaves_light" if sunny else "leaves_dark"] += _clump(
                center, radii, clump_rng, q["clump_subdivisions"])
            if season == "winter" and sunny:
                _snow_cap(parts["snow"], center, radii, rng, q)
        if layout in BRANCHED:
            for center, _, _ in clumps:
                start = (0.0, d["base"] + rng.uniform(0.0, 0.2) * d["crown_h"], 0.0)
                end = tuple(c * 0.85 + s * 0.15 for c, s in zip(center, start))
                parts["bark"] += _tube(start, end, r * 0.45, r * 0.2, q["branch_sides"])

    accent = _seasonal_accent(genus, opts, season)
    if accent:
        _accents(parts["accent"], accent[0], clumps, d, rng, q)

    dark, light = _seasonal_palette(dark, light, genus, season, evergreen, seed)
    if mode == "christmas":
        dark = _mix_color(dark if evergreen else "#1e6540", "#12562e", 0.25)
        light = _mix_color(light if evergreen else "#589758", "#6bac5b", 0.25)
    colors = {"bark": opts.get("bark", DEFAULT_BARK), "bark_detail": _bark_detail_color(opts),
              "leaves_dark": dark, "leaves_light": light,
              "accent": accent[1] if accent else "#ffffff", "snow": "#e9f5fc", **GROUND_COLORS}
    if mode in FESTIVAL_SEASONS:
        festival_rng = random.Random(f"{mode}-{seed}")
        _festival_tree(parts, colors, d, trunk_top, mode, festival_rng)
        if layout == "conifer_tiers" and not bare and mode in {"christmas", "oktoberfest", "silvester"}:
            _festival_conifer(parts, colors, d, q, mode, festival_rng)
        elif mode == "christmas" and clumps:
            _christmas_canopy(parts, colors, clumps, d, festival_rng)
    if ground:
        # Own random stream, so adding the ground doesn't change the tree
        _ground(parts, colors, d, q, random.Random(f"ground-{seed}"), mode)
    nodes = []
    if weather:
        from weather_scene import COLORS, weather_nodes  # weather_scene imports this module
        time = time or ("night" if night else "day")
        nodes = weather_nodes(d, weather, intensity, time, random.Random(f"weather-{seed}"))
        for node in nodes:
            node["parts"] = [(tris, _hex_to_linear(COLORS[name]), name, opts)
                             for tris, name, opts in node["parts"]]
    if envelopes:
        from envelopes import COLORS as PAPER, envelope_nodes  # envelopes imports this module
        for node in envelope_nodes(d, envelopes):
            node["parts"] = [(tris, _hex_to_linear(PAPER[name]), name, opts)
                             for tris, name, opts in node["parts"]]
            nodes.append(node)
    if gifts:
        from gift_scene import COLORS as GIFT_COLORS, gift_nodes  # gift_scene imports this module
        for node in gift_nodes(d, list(gifts), clumps, bare):
            node["parts"] = [(tris, _hex_to_linear(GIFT_COLORS[name]), name, opts)
                             for tris, name, opts in node["parts"]]
            nodes.append(node)
    return _to_glb([(tris, _hex_to_linear(colors[name]), name)
                    for name, tris in parts.items() if tris], mode, nodes)


def _seasonal_accent(genus, options, season):
    accent = options.get("accent")
    if season == "spring":
        if accent and accent[0] in {"blossom", "candles"}:
            return accent
        return SPRING_BLOSSOMS.get(genus)
    if season == "autumn" and accent and accent[0] in AUTUMN_ACCENTS:
        return accent
    return None


def _seasonal_palette(dark, light, genus, season, evergreen, seed):
    if season == "spring":
        dark, light = _mix_color(dark, "#abd966", 0.24), _mix_color(light, "#d9eb92", 0.25)
    elif season == "autumn" and not evergreen:
        dark, light = AUTUMN_PALETTES.get(genus, ("#aa612a", "#e6b34b"))
    elif season == "autumn":
        dark, light = _mix_color(dark, "#566042", 0.18), _mix_color(light, "#7e8351", 0.18)
    elif season == "winter":
        dark, light = _mix_color(dark, "#284b50", 0.35), _mix_color(light, "#8cb4a7", 0.25)

    rng = random.Random(f"palette-{seed}")
    tint = rng.choice(("#ffe4a6", "#4e584c", "#b6daca"))
    amount = rng.uniform(0.03, 0.13)
    return _mix_color(dark, tint, amount), _mix_color(light, tint, amount)


def _mix_color(color, other, amount):
    channels = (round(int(color[i:i + 2], 16) * (1 - amount) + int(other[i:i + 2], 16) * amount)
                for i in (1, 3, 5))
    return "#" + "".join(f"{channel:02x}" for channel in channels)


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


def _conifer_tiers(parts, d, q, snowy=False):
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
        if snowy:
            parts["snow"] += _revolve([(y0 + h * 0.36, r * 0.65),
                                       (y0 + h * 0.58, r * 0.46), (y0 + h * 1.06, 0.0)],
                                      sides, angle_offset=i * math.pi / sides)
    parts["leaves_light"] += _revolve([(base + H * 0.82, R * 0.12), (base + H, 0.0)],
                                      max(4, q["cone_sides"] * 2 // 3))


def _winter_branches(parts, clumps, d, q, rng, trunk_top, layout):
    """Trace the leaf-on silhouette with a tapered leader and forked limbs."""
    bark, snow = parts["bark"], parts["snow"]
    radius, height = d["trunk_r"], d["height"]
    lean_x, lean_z = (v * d["crown_r"] for v in d["lean"])
    leader = (lean_x * 0.4, height * 0.81, lean_z * 0.4)
    bark += _tube((0, trunk_top, 0), leader, radius * 0.55, radius * 0.26, q["trunk_sides"])
    bark += _tube(leader, (lean_x, height, lean_z), radius * 0.26, radius * 0.04, q["branch_sides"])

    for center, radii, _ in clumps:
        x, y, z = center
        if math.hypot(x, z) < radii[0] * 0.25:
            # Columnar and pyramidal crowns also have clumps centered on the trunk.
            angle = rng.uniform(0, math.tau)
            x, z = math.cos(angle) * radii[0], math.sin(angle) * radii[0]
        start_y = max(d["base"] * 0.85, min(y - d["crown_h"] * 0.2, trunk_top))
        rise = y - start_y
        joint = (0.48 * x, start_y + 0.6 * rise, 0.48 * z)
        tip_y = y - 0.4 * radii[1] if layout == "weeping" else y + 0.45 * radii[1]
        tip = (x * 1.24, tip_y, z * 1.24)
        limb_r = radius * rng.uniform(0.18, 0.35)
        sides = q["branch_sides"]
        bark += _tube((0, start_y, 0), joint, limb_r, limb_r * 0.6, sides)
        bark += _tube(joint, tip, limb_r * 0.6, limb_r * 0.07, sides)
        for direction in (-1, 1):
            fork = (x * 0.91 - direction * z * 0.32, y + rng.uniform(0.1, 0.65) * radii[1],
                    z * 0.91 + direction * x * 0.32)
            bark += _tube(joint, fork, limb_r * 0.35, limb_r * 0.06, sides)
        if rng.random() < 0.38:
            offset = (0, limb_r * 0.42, 0)
            snow += _tube(tuple(a + b for a, b in zip(joint, offset)),
                          tuple(a + b for a, b in zip(tip, offset)),
                          limb_r * 0.45, limb_r * 0.06, sides)


def _snow_cap(out, center, radii, rng, q):
    x, y, z = center
    rx, ry, rz = radii
    out.extend(_clump((x, y + ry * 0.65, z), (rx * 0.82, ry * 0.43, rz * 0.82),
                      random.Random(rng.random()), min(1, q["clump_subdivisions"])))


# --- Ground ------------------------------------------------------------------

def _ground(parts, colors, d, q, rng, mode):
    """Faceted tile with an earthy rim and season-specific surface details."""
    size = max(1.3 * d["crown_r"], 6 * d["trunk_r"])
    bump = 0.035 * size
    thickness = 0.1 * size
    segments, rings = q["ground_segments"], q["ground_rings"]
    season = base_season(mode)
    winter = season == "winter"
    surface, contrast = ("ground_snow", "ground_snow_shadow") if winter else ("grass", "grass_light")
    for name in (surface, contrast, "dirt"):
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
        parts[contrast if rng.random() < 0.3 else surface].append(_facing(tri, (0, 1, 0)))

    # Earthy rim, slightly tapered towards the bottom
    rim = top[-1]
    bottom = [(x * 0.9, -thickness, z * 0.9) for x, _, z in rim]
    for k in range(segments):
        k1 = (k + 1) % segments
        for tri in ((bottom[k], bottom[k1], rim[k1]), (bottom[k], rim[k1], rim[k])):
            out = tuple(sum(v[i] for v in tri) / 3 for i in (0, 1, 2))
            parts["dirt"].append(_facing(tri, (out[0], 0, out[2])))
        parts["dirt"].append(_facing(((0, -thickness, 0), bottom[k], bottom[k1]), (0, -1, 0)))

    if winter or season == "spring" or mode in {"halloween", "oktoberfest"}:
        # Scatter decorations on the actual terrain, away from the trunk and rim.
        centroids = (tuple(sum(axis) / 3 for axis in zip(*tri)) for tri in tris)
        spots = [point for point in centroids if 0.34 * size < math.hypot(point[0], point[2]) < 0.78 * size]
        if winter:
            colors.update(SNOW_GROUND_COLORS)
            _snowdrifts(parts[surface], spots, size, rng)
        elif season == "spring":
            _spring_ground_flowers(parts, colors, spots, size, rng)
        _festival_ground(parts, colors, spots, size, mode, rng)
    else:
        _ground_flowers(parts, colors, size, bump, rng)


def _snowdrifts(out, spots, size, rng):
    for x, y, z in rng.sample(spots, min(len(spots), rng.randint(3, 5))):
        radius = size * rng.uniform(0.08, 0.14)
        out.extend(_clump((x, y, z), (radius, radius * 0.45, radius * 0.75), rng, 1))


def _spring_ground_flowers(parts, colors, spots, size, rng):
    stems = parts.setdefault("flower_stem", [])
    colors["flower_center"] = "#ffc858"
    centers = parts.setdefault("flower_center", [])
    palette = ("#ffffff", "#f48fb1", "#c5a3e0", "#ffd54f")
    count = min(len(spots), rng.randint(10, 15))
    for i, (x, y, z) in enumerate(rng.sample(spots, count)):
        radius = size * rng.uniform(0.035, 0.06)
        head = (x, y + radius * rng.uniform(1.2, 2), z)
        stems.extend(_tube((x, y - radius * 0.12, z), head, radius * 0.13, radius * 0.08, 4))
        color = palette[i % len(palette)]
        material = f"flower_{color[1:]}"
        colors[material] = color
        parts.setdefault(material, []).extend(_blossom(head, radius, rng))
        centers.extend(_octahedron((x, head[1] + radius * 0.26, z),
                                  (radius * 0.33, radius * 0.2, radius * 0.33)))


def _ground_flowers(parts, colors, size, bump, rng):
    stems = parts.setdefault("flower_stem", [])
    petal_size = 0.06 * size
    for _ in range(rng.randint(4, 9)):
        a = rng.uniform(0, 2 * math.pi)
        dist = rng.uniform(0.35, 0.82) * size
        x, z = dist * math.cos(a), -dist * math.sin(a)
        head_y = bump + rng.uniform(0.6, 1.4) * petal_size
        stems.extend(_tube((x, -bump, z), (x, head_y, z), petal_size * 0.12, petal_size * 0.1, 3))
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


# --- Festival decorations ---------------------------------------------------

FESTIVAL_PALETTES = {
    "christmas": ("#db353f", "#ffd566", "#54cbb3"),
    "easter": ("#f6a3c0", "#9bceff", "#d3a6ef", "#ffdc7f"),
    "oktoberfest": ("#246bbc", "#fffaf0"),
    "halloween": ("#eb7424", "#ffa330", "#ce4c2e"),
    "silvester": ("#ffd063", "#eaf1ff", "#f6ad53"),
}


def _paint(parts, colors, name, color, triangles):
    colors[name] = color
    parts.setdefault(name, []).extend(triangles)


def _festival_tree(parts, colors, d, trunk_top, mode, rng):
    """Wrap a garland around the trunk and attach themed ornaments to the cord."""
    radius, height = d["trunk_r"], d["height"]
    size = min(radius * 0.56, height * 0.032)
    phase = rng.uniform(0, math.tau)
    points = []
    for step in range(49):
        progress = step / 48
        angle = phase + math.tau * 1.6 * progress
        y = trunk_top * (0.22 + 0.55 * progress)
        taper = (y - 0.04 * height) / (trunk_top - 0.04 * height)
        distance = radius * (1 - 0.45 * taper) + size * 0.13
        points.append((distance * math.cos(angle), y, distance * math.sin(angle)))
    cord_color = "#fff1ca" if mode == "oktoberfest" else "#b99554"
    cord = []
    for start, end in zip(points, points[1:]):
        cord.extend(_tube(start, end, size * 0.10, size * 0.10, 4))
    palette = FESTIVAL_PALETTES[mode]
    spacing = 8 if mode == "oktoberfest" else 4
    for i, (x, y, z) in enumerate(points[2::spacing]):
        outward = _normalize((x, 0, z))
        color_index = i % len(palette)
        name = f"{mode}_ornament_{color_index}"
        if mode == "oktoberfest":
            _oktoberfest_banner(parts, colors, (x, y, z), outward, size * 2.1)
            continue
        else:
            scale = size * rng.uniform(0.7, 1.0)
            center = (x + outward[0] * scale * 0.7, y - scale,
                      z + outward[2] * scale * 0.7)
            hanger_end = (center[0], center[1] + scale * 0.55, center[2])
            cord.extend(_tube((x, y, z), hanger_end, size * 0.065, size * 0.045, 4))
            if mode == "easter":
                triangles = _egg(center, scale)
                _paint(parts, colors, "easter_egg_band", "#fff6dc",
                       _revolve([(center[1] - scale * 0.22, scale * 0.81),
                                 (center[1] + scale * 0.03, scale * 0.81)], 10, center))
            elif mode == "halloween":
                triangles = _pumpkin(parts, colors, center, outward, scale, rng)
            elif mode == "silvester":
                triangles = _festive_star(center, outward, scale * 1.12, i * math.pi / 10)
            else:
                triangles = _clump(center, (scale * 0.72,) * 3, rng, 1)
        _paint(parts, colors, name, palette[color_index], triangles)
    _paint(parts, colors, f"{mode}_cord", cord_color, cord)


def _oktoberfest_banner(parts, colors, anchor, outward, size, outward_slope=0.22):
    """Blue lozenges on ivory cloth, readable from both sides."""
    x, y, z = anchor
    ox, _, oz = outward

    def point(side, drop, layer=0):
        depth = drop * outward_slope + layer
        return (x + (oz * side + ox * depth) * size, y - drop * size,
                z + (-ox * side + oz * depth) * size)

    a, b, c, d, tip = [point(*uv) for uv in ((-0.83, 0), (0.83, 0), (0.83, 1.42),
                                             (-0.83, 1.42), (0, 1.83))]
    panel = [_facing(face, outward) for face in ((a, b, c), (a, c, d), (d, c, tip))]
    _paint(parts, colors, "oktoberfest_cloth", FESTIVAL_PALETTES["oktoberfest"][1],
           [*panel, *(tri[::-1] for tri in panel)])
    diamonds = []
    for layer in (-0.012, 0.012):
        normal = outward if layer > 0 else tuple(-value for value in outward)
        for u, v in ((-0.41, 0.46), (0.41, 0.46), (0, 1.17)):
            top, right, bottom, left = (point(uu, vv, layer) for uu, vv in
                                        ((u, v - 0.40), (u + 0.37, v),
                                         (u, v + 0.40), (u - 0.37, v)))
            diamonds.extend((_facing((top, right, bottom), normal), _facing((top, bottom, left), normal)))
    _paint(parts, colors, "oktoberfest_diamonds", FESTIVAL_PALETTES["oktoberfest"][0], diamonds)


def _festival_conifer(parts, colors, d, q, mode, rng):
    """Attach decorations to the exposed lower tier, outside the dense needles."""
    radius = d["crown_r"]
    tier_fraction = 0.22
    tier_height = d["crown_h"] * 0.34
    y = d["base"] + tier_height * tier_fraction
    half_face = math.pi / q["cone_sides"]
    palette = FESTIVAL_PALETTES[mode]
    phase = rng.uniform(0, math.tau)
    count = 6 if mode == "oktoberfest" else 12
    for i in range(count):
        angle = phase + i * math.tau / count
        outward = (math.cos(angle), 0, math.sin(angle))
        face_offset = angle % (2 * half_face) - half_face
        distance = radius * (1 - tier_fraction) * math.cos(half_face) / math.cos(face_offset)
        anchor = (outward[0] * distance, y, outward[2] * distance)
        if mode == "oktoberfest":
            _oktoberfest_banner(parts, colors, anchor, outward, radius * 0.13,
                                outward_slope=radius / tier_height + 0.13)
            continue
        size = radius * rng.uniform(0.09, 0.13)
        center = (anchor[0] + outward[0] * size, y - size * 0.4,
                  anchor[2] + outward[2] * size)
        hanger = _tube(anchor, center, size * 0.09, size * 0.055, 4)
        _paint(parts, colors, f"{mode}_canopy_hangers", "#ceaa58", hanger)
        mesh = (_festive_star(center, outward, size, i * math.pi / 10) if mode == "silvester"
                else _clump(center, (size * 0.78,) * 3, rng, 1))
        color = i % len(palette)
        _paint(parts, colors, f"{mode}_canopy_{color}", palette[color], mesh)


def _christmas_canopy(parts, colors, clumps, d, rng):
    palette = FESTIVAL_PALETTES["christmas"]
    weights = [radii[0] for _, radii, _ in clumps]
    radius = d["crown_r"]
    for i in range(12):
        size = radius * rng.uniform(0.06, 0.10)
        center = _accent_spot("bauble", clumps, weights, size, rng)
        if center is not None:
            color = i % len(palette)
            _paint(parts, colors, f"christmas_canopy_{color}", palette[color],
                   _clump(center, (size,) * 3, rng, 1))


def _festive_star(center, outward, size, turn=0):
    """A beveled five-point star with a metallic-looking faceted face."""
    x, y, z = center
    ox, _, oz = outward
    rim = []
    for i in range(10):
        angle = turn + i * math.tau / 10
        radius = size if i % 2 == 0 else size * 0.41
        offset = radius * math.sin(angle)
        rim.append((x + oz * offset, y + radius * math.cos(angle), z - ox * offset))
    front = (x + ox * size * 0.21, y, z + oz * size * 0.21)
    back = (x - ox * size * 0.21, y, z - oz * size * 0.21)
    return [_facing((cap, a, b), direction)
            for a, b in zip(rim, rim[1:] + rim[:1])
            for cap, direction in ((front, outward), (back, (-ox, 0, -oz)))]


def _egg(center, size):
    y = center[1]
    profile = ((-1.05, 0), (-0.90, 0.45), (-0.48, 0.77), (-0.10, 0.80),
               (0.32, 0.65), (0.77, 0.36), (1.04, 0))
    return _revolve([(y + height * size, radius * size) for height, radius in profile], 10, center)


def _pumpkin(parts, colors, center, outward, size, rng):
    x, y, z = center
    ox, _, oz = outward
    stem = _tube((x, y + 0.67 * size, z), (x + 0.15 * size, y + 1.04 * size, z),
                 size * 0.17, size * 0.11, 5)
    _paint(parts, colors, "halloween_stems", "#5f6d38", stem)

    def face_point(side, up, depth):
        return (x + (oz * side + ox * depth) * size, y + up * size,
                z + (-ox * side + oz * depth) * size)

    eyes = []
    for side in (-0.35, 0.35):
        eyes.append(_facing((face_point(side - 0.16, 0.05, 0.96),
                             face_point(side + 0.16, 0.05, 0.96),
                             face_point(side, 0.36, 0.96)), outward))
    mouth = _facing((face_point(-0.38, -0.13, 0.96), face_point(0.38, -0.13, 0.96),
                     face_point(0, -0.38, 0.96)), outward)
    _paint(parts, colors, "halloween_faces", "#4a2234", [*eyes, mouth])
    return _clump(center, (size, size * 0.75, size), rng, 1)


def _festival_ground(parts, colors, spots, size, mode, rng):
    if mode in {"oktoberfest", "silvester"}:
        _festival_ground_showpieces(parts, colors, spots, size, mode, rng)
        return
    if mode not in {"christmas", "easter", "halloween"}:
        return
    for i, (x, y, z) in enumerate(rng.sample(spots, min(4, len(spots)))):
        scale = size * rng.uniform(0.09, 0.14)
        center = (x, y + scale * 0.73, z)
        if mode == "christmas":
            triangles = _gift(parts, colors, (x, y, z), scale)
        elif mode == "easter":
            triangles = _egg(center, scale)
        else:
            triangles = _pumpkin(parts, colors, center, _normalize((x, 0, z)), scale, rng)
        palette = FESTIVAL_PALETTES[mode]
        _paint(parts, colors, f"{mode}_ground_{i}", palette[i % len(palette)], triangles)


def _festival_ground_showpieces(parts, colors, spots, size, mode, rng):
    placements = []
    if mode == "silvester":
        spots = [point for point in spots if math.hypot(point[0], point[2]) > 0.59 * size]
    for point in rng.sample(spots, len(spots)):
        if all(math.hypot(point[0] - x, point[2] - z) > 0.31 * size for x, _, z in placements):
            placements.append(point)
        if len(placements) == 3:
            break
    for i, (x, y, z) in enumerate(placements):
        scale = size * rng.uniform(0.11, 0.15)
        if mode == "oktoberfest":
            _pretzel(parts, colors, (x, y, z), scale, rng.uniform(0, math.tau))
        else:
            _silvester_sparkler(parts, colors, (x, y, z), scale, i)


def _pretzel(parts, colors, position, size, angle):
    """A looped pretzel with crossed ends and coarse salt."""
    x, y, z = position
    cos_angle, sin_angle = math.cos(angle), math.sin(angle)
    outline = ((-.29, .60), (-.10, .24), (.35, -.30), (.59, -.43), (.82, -.31),
               (.95, -.06), (.87, .23), (.65, .49), (.34, .64), (0, .69),
               (-.34, .64), (-.65, .49), (-.87, .23), (-.95, -.06), (-.82, -.31),
               (-.59, -.43), (-.35, -.30), (.10, .24), (.29, .60))
    path = [(x + size * (u * cos_angle - v * sin_angle), y + size * .16,
             z + size * (u * sin_angle + v * cos_angle)) for u, v in outline]
    dough = []
    for a, b in zip(path, path[1:]):
        dough.extend(_tube(a, b, size * .145, size * .145, 6))
    for point in path[1:-1]:
        dough.extend(_octahedron(point, (size * .145,) * 3))
    _paint(parts, colors, "oktoberfest_ground_pretzels", "#ac5b2d", dough)
    salt = []
    for px, py, pz in path[2:-2:2]:
        salt.extend(_box((px, py + size * .145, pz), (size * .035,) * 3))
    _paint(parts, colors, "oktoberfest_ground_salt", "#fff2dc", salt)


def _silvester_sparkler(parts, colors, position, size, index):
    x, y, z = position
    top = (x, y + size * (2.0 + index * .44), z)
    handle = _tube((x, y - size * .13, z), top, size * .055, size * .038, 5)
    _paint(parts, colors, "silvester_ground_stems", "#445273", handle)
    palette = FESTIVAL_PALETTES["silvester"]
    # Two intersecting star profiles read as a sparkler from any orbit angle.
    sparks = _festive_star(top, (1, 0, 0), size, index * .33)
    sparks += _festive_star(top, (0, 0, 1), size * .84, .22 + index * .33)
    _paint(parts, colors, f"silvester_ground_sparkler_{index}", palette[index], sparks)


def _gift(parts, colors, position, size):
    x, y, z = position
    top = y + size * 1.1
    ribbons = _box((x, top, z), (size * 0.84, size * 0.055, size * 0.16))
    ribbons += _box((x, top, z), (size * 0.16, size * 0.058, size * 0.74))
    _paint(parts, colors, "christmas_gift_ribbon", "#fff1c3", ribbons)
    return _box((x, y + size * 0.50, z), (size * 0.83, size * 0.60, size * 0.73))


def _box(center, half_size):
    """An outward-facing cuboid given its center and half dimensions."""
    points = [tuple(c + h * sign for c, h, sign in zip(center, half_size, signs))
              for signs in ((-1, -1, -1), (-1, -1, 1), (-1, 1, -1), (-1, 1, 1),
                            (1, -1, -1), (1, -1, 1), (1, 1, -1), (1, 1, 1))]
    faces = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1),
             (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
    return [tuple(points[i] for i in indices)
            for a, b, c, d in faces for indices in ((a, b, c), (a, c, d))]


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
            out += _blossom(p, s, rng)
        else:
            out += _octahedron(p, (s, s, s))


def _blossom(center, size, rng):
    """Five raised petals around a small faceted flower center."""
    x, y, z = center
    phase = rng.uniform(0, math.tau)
    petals = _octahedron(center, (size * 0.46, size * 0.35, size * 0.46))
    for i in range(5):
        angle = phase + math.tau * i / 5
        point = (x + size * 0.57 * math.cos(angle), y + size * 0.12,
                 z + size * 0.57 * math.sin(angle))
        petals += _octahedron(point, (size * 0.46, size * 0.25, size * 0.46))
    return petals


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
    return [(px, pz, py), (pz, nx, py), (nx, nz, py), (nz, px, py),
            (pz, px, ny), (nx, pz, ny), (nz, nx, ny), (px, nz, ny)]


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

def _to_glb(parts, mode, extra_nodes=()):
    """parts: [(triangles, linear rgb, name)] -> .glb bytes, one material per part.

    extra_nodes: [{"name", "parts": [(triangles, linear rgb, name, opts)],
    "translation"?, "animation"?}] become own nodes next to the tree; opts may
    set "emissive" (0..1 glow) and "alpha" (< 1 is see-through). Each
    animation is {"path", "interpolation", "times", "values"}; all of them are
    joined into one looping glTF animation.
    """
    extras = {"season": base_season(mode)}
    if mode in FESTIVAL_SEASONS:
        extras["mode"] = mode
    gltf = {"asset": {"version": "2.0", "generator": "tree-api stylize.py"},
            "scene": 0, "scenes": [{"nodes": [0]}],
            "nodes": [{"mesh": 0, "name": "tree", "extras": extras}],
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
