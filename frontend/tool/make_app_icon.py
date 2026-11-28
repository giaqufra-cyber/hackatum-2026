"""Draws the app icon: a low-poly tree like the 3D models (faceted two-tone
crown, tapered trunk, floating grass tile) on a flat sky. Writes a 1024 px PNG.

Needs Pillow (pip install pillow). Usage, from frontend/:
    python tool/make_app_icon.py icon.png
Then resize icon.png onto every existing icon file (android/…/mipmap-*,
ios/…/AppIcon.appiconset, macos/…/AppIcon.appiconset, web/favicon.png,
web/icons), keeping each file's size."""

import math
import random
import sys

from PIL import Image, ImageDraw

SS = 2  # supersampling
N = 1024 * SS
LIGHT = math.radians(-135)  # light from the top left

SKY, SKY_A, SKY_B = "#cfe8f7", "#c8e4f5", "#d6ecf9"
LEAF_DARK, LEAF_LIGHT = "#4e8f3a", "#7cbf55"
BARK, BARK_DARK = "#7a5236", "#5e3e28"
GRASS, GRASS_LIGHT, DIRT, DIRT_DARK = "#8cc152", "#a5d16a", "#8b6a4a", "#6e533a"


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


def mix(a, b, t):
    a, b = rgb(a), rgb(b)
    t = max(0.0, min(1.0, t))
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def S(*pts):
    return [(x * SS, y * SS) for x, y in pts]


def shade(tri):
    """0..1: how much a facet faces the light (by its direction from the clump centre)."""
    (ax, ay), (bx, by), (cx, cy) = tri
    mx, my = (bx + cx) / 2 - ax, (by + cy) / 2 - ay
    return 0.5 + 0.5 * math.cos(math.atan2(my, mx) - LIGHT)


def clump(d, cx, cy, r, rng, dark=LEAF_DARK, light=LEAF_LIGHT, squash=0.92, bias=0.0):
    """A faceted ball: a fan of triangles around a slightly off-centre peak."""
    n = 9
    off = rng.uniform(0, 2 * math.pi)
    rim = [(cx + r * rng.uniform(0.9, 1.05) * math.cos(off + 2 * math.pi * i / n),
            cy + r * squash * rng.uniform(0.9, 1.05) * math.sin(off + 2 * math.pi * i / n))
           for i in range(n)]
    peak = (cx - 0.18 * r, cy - 0.2 * r)  # the top of the ball leans to the light
    # Inner ring for a second row of facets
    inner = [(peak[0] + (x - peak[0]) * 0.5 + rng.uniform(-0.05, 0.05) * r,
              peak[1] + (y - peak[1]) * 0.5 + rng.uniform(-0.05, 0.05) * r) for x, y in rim]
    tris = []
    for i in range(n):
        j = (i + 1) % n
        tris += [(peak, inner[i], inner[j]), (inner[i], rim[i], rim[j]), (inner[i], rim[j], inner[j])]
    for t in tris:
        s = shade((peak, *t[1:])) if t[0] is peak else shade((peak, t[1], t[2]))
        # Outer facets a bit darker than the top: reads as a rounded ball
        outer = t[0] is not peak
        s = s * (0.85 if outer else 1.0) + bias + rng.uniform(-0.07, 0.07)
        d.polygon(S(*t), fill=mix(dark, light, s))


def main(out):
    rng = random.Random(7)
    img = Image.new("RGB", (N, N), rgb(SKY))
    d = ImageDraw.Draw(img)

    # Sky: a few big, faint facets
    pts = [(0, 0), (1024, 0), (1024, 1024), (0, 1024), (300, 220), (760, 140), (880, 560), (180, 700)]
    for tri, c in [((0, 1, 5), SKY_B), ((0, 4, 5), SKY_A), ((1, 2, 6), SKY_A), ((1, 5, 6), SKY_B),
                   ((2, 3, 7), SKY_B), ((2, 6, 7), SKY_A), ((3, 0, 4), SKY_B), ((3, 4, 7), SKY_A)]:
        d.polygon(S(*(pts[i] for i in tri)), fill=rgb(c))

    # Ground tile: faceted top, earthy rim
    gx, gy, rx, ry, thick = 512, 790, 330, 92, 62
    n = 12
    top = [(gx + rx * rng.uniform(0.96, 1.03) * math.cos(2 * math.pi * i / n),
            gy + ry * rng.uniform(0.94, 1.04) * math.sin(2 * math.pi * i / n)) for i in range(n)]
    for i in range(n):  # rim (front half shows)
        a, b = top[i], top[(i + 1) % n]
        if a[1] >= gy - 5 or b[1] >= gy - 5:
            lower = [(b[0] * 0.97 + gx * 0.03, b[1] + thick), (a[0] * 0.97 + gx * 0.03, a[1] + thick)]
            d.polygon(S(a, b, *lower), fill=mix(DIRT_DARK, DIRT, 0.4 + 0.5 * (i % 2)))
    centre = (gx - 20, gy - 8)
    for i in range(n):
        a, b = top[i], top[(i + 1) % n]
        s = 0.5 + 0.5 * math.cos(math.atan2((a[1] + b[1]) / 2 - gy, (a[0] + b[0]) / 2 - gx) - LIGHT)
        d.polygon(S(centre, a, b), fill=mix(GRASS, GRASS_LIGHT, s * 0.8 + rng.uniform(-0.1, 0.1)))

    # Trunk: tapered, lit side and shadow side
    bx, by, tyy = 512, 792, 470
    left = [(bx - 40, by), (bx - 22, tyy)]
    right = [(bx + 40, by), (bx + 22, tyy)]
    mid = [(bx + 4, by), (bx + 2, tyy)]
    d.polygon(S(left[0], mid[0], mid[1], left[1]), fill=rgb(BARK))
    d.polygon(S(mid[0], right[0], right[1], mid[1]), fill=rgb(BARK_DARK))
    # Two branches into the crown
    d.polygon(S((bx - 8, 560), (bx - 120, 455), (bx - 104, 446), (bx - 2, 530)), fill=rgb(BARK))
    d.polygon(S((bx + 6, 540), (bx + 112, 440), (bx + 124, 452), (bx + 12, 568)), fill=rgb(BARK_DARK))

    # Crown: back clumps darker, front ones lighter
    for cx, cy, r, bias in [(370, 400, 150, -0.12), (660, 385, 150, -0.12), (512, 255, 165, -0.05),
                            (400, 300, 140, 0.0), (630, 290, 135, -0.02),
                            (512, 420, 175, 0.05), (360, 470, 115, 0.0), (668, 470, 118, -0.05)]:
        clump(d, cx, cy, r, rng, bias=bias)

    # A few flowers on the grass
    for fx, fy, c in [(300, 800, "#ffffff"), (712, 790, "#f48fb1"), (640, 830, "#ffd54f"),
                      (380, 835, "#c5a3e0"), (590, 770, "#ffffff")]:
        d.polygon(S((fx, fy - 9), (fx + 9, fy), (fx, fy + 9), (fx - 9, fy)), fill=rgb(c))
        d.polygon(S((fx, fy - 3), (fx + 3, fy), (fx, fy + 3), (fx - 3, fy)), fill=rgb("#f9c74f"))

    img.resize((1024, 1024), Image.LANCZOS).save(out)


if __name__ == "__main__":
    main(sys.argv[1])
