"""Low-poly weather around a stylized tree (same faceted, flat-shaded look).

`weather_nodes(d, kind, intensity, time, rng)` returns extra glTF nodes for
scripts/stylize._to_glb: clouds made of faceted clumps (like the leaf clumps), a spiky
sun (high at day, low and orange in the morning or evening) or a moon with stars, falling rain drops or snow flakes, a
see-through haze of fog and lightning. Moving parts carry keyframes; all of them loop together in one
animation of LOOP_S seconds (model-viewer plays it with `autoplay`).

Sizes follow the tree: `d` is the dict from scripts/stylize._dimensions, so a small
tree gets a small sky. Units are metres, Y is up.
"""

import math

from scripts.stylize import _clump, _octahedron

# Same names as GET /weather's `kind` and the app's WeatherKind
KINDS = ("clear", "partlyCloudy", "cloudy", "fog", "drizzle", "rain", "snow", "thunder")
# Times of day (the app's DayTime)
TIMES = ("morning", "day", "evening", "night")

# Every moving part repeats a whole number of times within this loop
LOOP_S = 48.0

COLORS = {
    "cloud_light": "#f7f9fb", "cloud_shade": "#d6dde4",
    "storm_light": "#9aa6b2", "storm_shade": "#76828f",
    "sun": "#ffd23f", "sun_ray": "#ffad33", "sun_low": "#ffb347", "sun_low_ray": "#ff7a45",
    "moon": "#f3f0dc", "star": "#fff4b8",
    "rain": "#5fa8e8", "snow": "#ffffff", "bolt": "#ffe45c",
    # Fog: soft white puffs with a cool, slightly lilac tint in between
    "fog": "#eef2f6", "fog_tint": "#d8deea",
}

# kind -> (clouds, storm clouds?, falling: None/"rain"/"snow", fall period s)
SKY = {
    "clear": (0, False, None, None),
    "partlyCloudy": (1, False, None, None),
    "cloudy": (3, False, None, None),
    "fog": (2, False, None, None),
    "drizzle": (2, True, "rain", 1.6),
    "rain": (3, True, "rain", 1.2),
    "snow": (3, False, "snow", 6.0),
    "thunder": (3, True, "rain", 1.0),
}

# How many sheets of drops/flakes fall, each one shifted in phase
SHEETS = 6


def weather_nodes(d, kind, intensity, time, rng):
    """Extra nodes for _to_glb: [{"name", "parts", "translation"?, "animation"?}]."""
    if kind not in SKY:
        raise ValueError(f"weather must be one of: {', '.join(KINDS)}")
    if time not in TIMES:
        raise ValueError(f"time must be one of: {', '.join(TIMES)}")
    intensity = min(max(intensity, 0.0), 1.0)
    size = max(1.3 * d["crown_r"], 6 * d["trunk_r"])  # radius of the grass tile
    cloud_y = d["height"] + 0.35 * size
    n_clouds, storm, falling, period = SKY[kind]
    nodes = []

    if kind in ("clear", "partlyCloudy"):
        nodes.append(_moon(size, cloud_y, rng) if time == "night" else _sun(size, cloud_y, time))
    if n_clouds:
        nodes.append(_clouds(n_clouds, storm, size, cloud_y, rng))
    if kind == "fog":
        nodes += _fog(size, d["height"], rng)
    if falling:
        per_sheet = round((5 + 20 * intensity) * (1.4 if falling == "snow" else 1))
        if kind == "drizzle":
            per_sheet = max(3, per_sheet // 2)
        nodes += _falling(falling, per_sheet, period, size, cloud_y - 0.25 * size, rng)
    if kind == "thunder":
        nodes.append(_bolt(size, cloud_y, d["height"], rng))
    return nodes


# --- Sky parts -----------------------------------------------------------------

def _clouds(count, storm, size, y, rng):
    light, shade = ("storm_light", "storm_shade") if storm else ("cloud_light", "cloud_shade")
    parts = {light: [], shade: []}
    for i in range(count):
        a = 2 * math.pi * i / count + rng.uniform(-0.4, 0.4)
        dist = size * (0.35 if count == 1 else rng.uniform(0.45, 0.8))
        cx, cz = dist * math.cos(a), -dist * math.sin(a)
        cy = y + rng.uniform(-0.1, 0.1) * size
        scale = size * rng.uniform(0.28, 0.38)
        # A puffy row of faceted clumps: big one in the middle, smaller ones around
        puffs = [(0, 0.15, 0, 1.0)] + [
            (s * rng.uniform(0.75, 1.0), rng.uniform(-0.1, 0.1), rng.uniform(-0.35, 0.35),
             rng.uniform(0.6, 0.8)) for s in (-1, 1)
        ] + [(rng.uniform(-1.4, 1.4), -0.15, rng.uniform(-0.4, 0.4), rng.uniform(0.45, 0.6))
             for _ in range(2)]
        for px, py, pz, r in puffs:
            center = (cx + px * scale, cy + py * scale, cz + pz * scale)
            radii = (r * scale, r * scale * 0.75, r * scale * 0.9)
            # Upper puffs catch the light, lower ones are the shaded belly
            parts[light if py >= 0 else shade] += _clump(center, radii, rng, 0)
    return {"name": "clouds", "parts": _named(parts), "animation": _spin(1)}


def _sun(size, y, time="day"):
    """High up at day; in the morning low in the east (left as the camera
    starts), in the evening low in the west (right), and more orange."""
    if time == "day":
        center = (-0.85 * size, y + 0.35 * size, -0.45 * size)
        body_color, ray_color = "sun", "sun_ray"
    else:
        side = -1 if time == "morning" else 1
        center = (side * 1.05 * size, 0.45 * y, -0.45 * size)
        body_color, ray_color = "sun_low", "sun_low_ray"
    r = 0.22 * size
    body = _clump((0.0, 0.0, 0.0), (r, r, r), _Fixed(), 1)
    rays = []
    for i in range(12):
        # Spikes pointing out in all directions (golden-angle spiral on a sphere)
        z = 1 - 2 * (i + 0.5) / 12
        a = i * math.pi * (3 - math.sqrt(5))
        direction = (math.sqrt(1 - z * z) * math.cos(a), z, math.sqrt(1 - z * z) * math.sin(a))
        rays += _spike(direction, r * 1.05, r * 1.6, r * 0.22)
    return {"name": "sun", "translation": center, "animation": _spin(2),
            "parts": [(body, body_color, {"emissive": 0.9}), (rays, ray_color, {"emissive": 0.7})]}


def _moon(size, y, rng):
    r = 0.18 * size
    center = (-0.85 * size, y + 0.3 * size, -0.45 * size)
    moon = _clump(center, (r, r, r), rng, 1)
    stars = []
    for _ in range(14):
        a = rng.uniform(0, 2 * math.pi)
        dist = size * rng.uniform(0.3, 1.2)
        s = size * rng.uniform(0.025, 0.045)
        stars += _octahedron((dist * math.cos(a), y + rng.uniform(0.0, 0.6) * size,
                              -dist * math.sin(a)), (s, s, s))
    return {"name": "night_sky", "animation": _spin(1),
            "parts": [(moon, "moon", {"emissive": 0.6}), (stars, "star", {"emissive": 1.0})]}


# (name, from … to height as a share of the tree, puffs, opacity, turns per loop)
FOG_LAYERS = (
    ("fog", 0.1, 0.32, 15, 0.32, 1),  # thick along the grass
    ("fog_crown", 0.32, 0.75, 13, 0.26, -1),  # drifting through the crown
    ("fog_wisps", 0.72, 1.0, 7, 0.2, 1),  # thin wisps above
)


def _fog(size, height, rng):
    """A see-through haze over the scene: soft, round puffs in three layers that
    drift slowly in opposite directions. Each puff is a faint shell around a
    denser core, so its edge fades out; where puffs overlap the haze gets
    thicker, like a nebula. It stays over the grass tile, so the shadow the
    viewer draws for it falls under the tile."""
    nodes = []
    for name, low, high, count, alpha, turns in FOG_LAYERS:
        shell, core = [], []
        for _ in range(count):
            a = rng.uniform(0, 2 * math.pi)
            dist = 0.68 * size * math.sqrt(rng.uniform(0.0, 1.0))
            r = size * rng.uniform(0.26, 0.42)
            center = (dist * math.cos(a), height * rng.uniform(low, high), dist * math.sin(a))
            radii = (r, r * rng.uniform(0.5, 0.65), r * rng.uniform(0.8, 1.0))
            shell += _clump(center, radii, rng, 1)
            core += _clump(center, tuple(0.6 * x for x in radii), rng, 1)
        nodes.append({"name": name, "animation": _spin(turns),
                      "parts": [(shell, "fog", {"alpha": alpha * 0.5}),
                                (core, "fog_tint", {"alpha": alpha})]})
    return nodes


def _falling(kind, per_sheet, period, size, top, rng):
    """SHEETS layers of drops/flakes; each falls from `top` to the grass and
    starts again, shifted by 1/SHEETS of a period, so it rains steadily."""
    bottom = 0.05 * size
    fall = top - bottom
    nodes = []
    for k in range(SHEETS):
        tris = []
        for _ in range(per_sheet):
            a, rr = rng.uniform(0, 2 * math.pi), size * math.sqrt(rng.random()) * 0.95
            p = (rr * math.cos(a), top + rng.uniform(-0.1, 0.1) * size, -rr * math.sin(a))
            if kind == "rain":
                tris += _octahedron(p, (0.018 * size, 0.07 * size, 0.018 * size))
            else:
                s = 0.03 * size * rng.uniform(0.8, 1.2)
                tris += _clump(p, (s, s, s), rng, 0)
        phase = k / SHEETS
        nodes.append({"name": f"{kind}_{k}", "parts": [(tris, kind, {})],
                      "animation": _fall_keys(fall, period, phase)})
    return nodes


def _bolt(size, cloud_y, height, rng):
    """Zig-zag lightning bolt from the clouds, flashing twice every 4 s."""
    x = 0.55 * size
    y0, y1 = cloud_y - 0.2 * size, 0.55 * height
    w = 0.06 * size
    pts = [(x, y0)]
    for i in range(1, 5):
        pts.append((x + (0.12 if i % 2 else -0.05) * size, y0 + (y1 - y0) * i / 4))
    tris = []
    for (xa, ya), (xb, yb) in zip(pts, pts[1:]):
        tris += _octahedron(((xa + xb) / 2, (ya + yb) / 2, 0.2 * size),
                            (w + abs(xb - xa) / 2, abs(yb - ya) / 2 * 1.1, w))
    flash_period = 4.0
    keys = []
    for c in range(int(LOOP_S / flash_period)):
        t0 = c * flash_period
        keys += [(t0, 0), (t0 + 0.08, 1), (t0 + 0.16, 0), (t0 + 0.3, 1), (t0 + 0.36, 0)]
    times = [t for t, _ in keys] + [LOOP_S]
    values = [(v, v, v) for _, v in keys] + [(0, 0, 0)]
    return {"name": "lightning", "parts": [(tris, "bolt", {"emissive": 1.0})],
            "animation": {"path": "scale", "interpolation": "STEP",
                          "times": times, "values": values}}


# --- Shapes ------------------------------------------------------------------

def _spike(direction, r_in, r_out, width):
    """A four-sided pyramid pointing along `direction` (a sun ray)."""
    dx, dy, dz = direction
    # Two vectors perpendicular to the direction
    ux, uy, uz = (0.0, 1.0, 0.0) if abs(dy) < 0.9 else (1.0, 0.0, 0.0)
    px, py, pz = dy * uz - dz * uy, dz * ux - dx * uz, dx * uy - dy * ux
    n = math.sqrt(px * px + py * py + pz * pz)
    px, py, pz = px / n, py / n, pz / n
    qx, qy, qz = dy * pz - dz * py, dz * px - dx * pz, dx * py - dy * px
    tip = (dx * r_out, dy * r_out, dz * r_out)
    base = [tuple(c * r_in + width * (s * p + t * q) for c, p, q in
                  zip(direction, (px, py, pz), (qx, qy, qz)))
            for s, t in ((1, 0), (0, 1), (-1, 0), (0, -1))]
    return [(base[i], base[(i + 1) % 4], tip) for i in range(4)]


class _Fixed:
    """Stand-in rng for an even, wobble-free icosphere (the sun)."""

    @staticmethod
    def uniform(lo, hi):
        return 0.0 if lo < 0 < hi else lo


# --- Keyframes -----------------------------------------------------------------

def _spin(turns):
    """`turns` full turns around Y per loop (slow drift of clouds, sun, fog);
    negative turns the other way."""
    steps = 12 * abs(turns)
    times = [LOOP_S * i / steps for i in range(steps + 1)]
    values = [(0.0, math.sin(a / 2), 0.0, math.cos(a / 2))
              for a in (2 * math.pi * turns * i / steps for i in range(steps + 1))]
    return {"path": "rotation", "interpolation": "LINEAR", "times": times, "values": values}


def _fall_keys(fall, period, phase):
    """Y offset going 0 -> -fall every `period` s, started `phase` into the fall."""
    times, values = [], []
    # When this sheet reaches the grass (just before the next fall starts if
    # it starts at the top, so no two keys share a time)
    t_jump = period * (1 - phase) if phase > 0 else period - 1e-3
    for c in range(round(LOOP_S / period)):
        t0 = c * period
        times += [t0, t0 + t_jump]
        values += [(0.0, -fall * phase, 0.0), (0.0, -fall, 0.0)]
        if phase > 0:
            times += [t0 + t_jump + 1e-3]
            values += [(0.0, 0.0, 0.0)]
    times.append(LOOP_S)
    values.append((0.0, -fall * phase, 0.0))
    return {"path": "translation", "interpolation": "LINEAR", "times": times, "values": values}


def _named(parts):
    return [(tris, name, {}) for name, tris in parts.items() if tris]
