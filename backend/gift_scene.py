"""Low-poly versions of the gifts hanging on a tree: a Brezn, a coffee, a water
bottle or a beer mug (the "thing" items of gifts.py), each on a string tied
inside the crown, swinging gently.

`gift_nodes(d, items, clumps, bare)` returns extra glTF nodes for
scripts/stylize._to_glb, in the same flat-shaded style as the tree. `d` is the
dict from scripts/stylize._dimensions, `clumps` the crown's leaf clumps
((x, y, z), (rx, ry, rz), sunny) and `bare` whether they are bare winter
branches instead; without clumps the crown is a stack of cone tiers (conifers).
Each string starts inside a clump, on a branch or inside a tier, so it never
ends in mid-air, and the gift hangs clear of the leaves (beside the crown if
it reaches down to the grass). The gifts hang around the crown but not right in
front of the trunk, so they don't hide the envelopes. Each swings around its
hook, as part of the model's looping animation.
"""

import math

from gifts import ITEM_PRICES_CENTS
from scripts.stylize import _revolve, _tube
from weather_scene import LOOP_S

MAX_GIFTS = 6
ITEMS = tuple(ITEM_PRICES_CENTS)  # the items a shop can prepay (gifts.py)

COLORS = {
    "string": "#c0392b",  # a red ribbon, easy to see against leaves and bark
    "brezn": "#a8612a", "salt": "#f4efe6",
    "cup": "#f4efe6", "coffee": "#4a2c1a",
    "bottle": "#8fd3f4", "bottle_cap": "#2f74c0",
    "beer": "#e8a317", "foam": "#fffaf0", "glass": "#d9ecf2",
}

# Angles around the trunk (radians, 0 = the camera's start position), in the
# order gifts are hung: left and right of the front first, then further round
ANGLES = (0.55, -0.55, 1.45, -1.45, 2.4, -2.4)
SWING_S = 3.0  # one swing back and forth; LOOP_S is a whole number of these
SWING_DEG = 9


def gift_nodes(d, items, clumps=(), bare=False):
    """Extra nodes for _to_glb: one swinging node per gift in `items` (oldest first)."""
    if len(items) > MAX_GIFTS:
        raise ValueError(f"at most {MAX_GIFTS} gifts")
    if any(item not in ITEMS for item in items):
        raise ValueError(f"gifts must be from: {', '.join(ITEMS)}")
    crown = _Crown(d, clumps, bare)
    size = 0.085 * d["height"]
    hung = []  # (hook, string, size) of the gifts so far
    nodes = []
    for i, item in enumerate(items):
        hook, string, s = crown.place(ANGLES[i], size, hung)
        hung.append((hook, string, s))
        angle = math.atan2(hook[0], hook[2])
        parts = {"string": _tube((0.0, 0.0, 0.0), (0.0, -string, 0.0), 0.035 * s, 0.035 * s, 6)}
        SHAPES[item](parts, -string, s, angle)
        # Swing around the hook, across the radial direction, each a bit later;
        # the gift moves about as far on a long string as on a short one
        axis = (math.cos(angle), 0.0, -math.sin(angle))
        degrees = min(SWING_DEG, math.degrees(math.atan2(0.25 * s, string + s)))
        nodes.append({"name": f"gift_{i}_{item}", "translation": hook,
                      "parts": [(tris, name, {}) for name, tris in parts.items() if tris],
                      "animation": _swing(axis, degrees, phase=i * 0.37)})
    return nodes


class _Crown:
    """The leaves as solids (clump ellipsoids, or the conifer's cone tiers as
    scripts.stylize._conifer_tiers builds them), the points inside them a
    string can be tied to, and where a gift hangs clear of them."""

    def __init__(self, d, clumps, bare):
        self.d = d
        base, H, R = d["base"], d["crown_h"], d["crown_r"]
        self.clumps = [] if bare else list(clumps)
        self.tiers = []
        hooks = []
        if bare:
            # On the limb from the trunk to each clump (as _winter_branches
            # draws it): where it forks, and further out towards its tip
            for (x, y, z), (rx, ry, _), _ in clumps:
                if math.hypot(x, z) >= rx * 0.25:  # else its limb points somewhere random
                    start_y = max(base * 0.85, min(y - H * 0.2, base + 0.5 * H))
                    joint = (0.48 * x, start_y + 0.6 * (y - start_y), 0.48 * z)
                    tip = (1.24 * x, y + 0.45 * ry, 1.24 * z)
                    hooks += [tuple(j + t * (e - j) for j, e in zip(joint, tip))
                              for t in (0.0, 0.3, 0.55)]
        elif clumps:
            for (x, y, z), (rx, ry, _), _ in clumps:
                # Well inside the clump, in its lower half…
                hooks.append((x, y - 0.45 * ry, z))
                # …and near its lower outer edge, for gifts hanging beside a
                # crown that reaches down to the grass
                out = math.hypot(x, z)
                ux, uz = (x / out, z / out) if out > 1e-6 else (0.0, 1.0)
                for turn in (-0.6, 0.0, 0.6):
                    c, s = math.cos(turn), math.sin(turn)
                    dx, dz = ux * c - uz * s, ux * s + uz * c
                    hooks.append((x + 0.7 * rx * dx, y - 0.55 * ry, z + 0.7 * rx * dz))
        else:
            for i in range(5):
                y0 = base + i / 5.6 * H
                r, h = R * (1 - i / 5.6 * 0.85), 0.34 * H
                self.tiers.append((y0, r, h))
                # Just inside each tier's rim (inside the drooping lip)
                for k, y in ((0.88, y0 + 0.1 * h), (0.96, y0 + 0.025 * h)):
                    hooks += [(k * r * math.sin(a), y, k * r * math.cos(a))
                              for a in (j * math.tau / 16 for j in range(16))]
        self.hooks = hooks or [(0.0, base + 0.1 * H, 0.0)]

    def inside(self, p, margin=1.0):
        x, y, z = p
        if math.hypot(x, z) < 1.3 * self.d["trunk_r"] and y < self.d["height"]:
            return True
        for (cx, cy, cz), (rx, ry, rz), _ in self.clumps:
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 + ((z - cz) / rz) ** 2 < margin ** 2:
                return True
        for y0, r, h in self.tiers:
            if y0 - 0.02 * h <= y <= y0 + h and math.hypot(x, z) < margin * r * (1 - (y - y0) / h):
                return True
        return False

    def place(self, angle, size, hung):
        """(hook, string length, size) for a gift around `angle`: the best
        hook whose gift hangs clear of the leaves, the grass and the other
        gifts, preferring the right direction, low hooks, short strings and
        hooks far out (where the string is easy to see).
        Smaller gifts if nothing fits."""
        H = self.d["crown_h"]
        for s in (size, 0.75 * size, 0.55 * size):
            best = None
            for hook in self.hooks:
                if any(math.dist(hook, other) < 1e-6 for other, _, _ in hung):
                    continue
                string = self._string(hook, s, hung)
                if string is None:
                    continue
                turn = abs((math.atan2(hook[0], hook[2]) - angle + math.pi) % math.tau - math.pi)
                out = math.hypot(hook[0], hook[2]) / self.d["crown_r"]
                cost = (turn + 0.6 * (hook[1] - self.d["base"]) / H + 0.4 * string / H
                        - 0.3 * out)
                if best is None or cost < best[0]:
                    best = (cost, hook, string)
            if best:
                return best[1], best[2], s
        # Nothing fits (a crown full to the grass all round): hang it anyway
        hook = min(self.hooks, key=lambda p: p[1])
        return hook, max(0.3 * size, hook[1] - 0.6 * size), 0.5 * size

    def _string(self, hook, s, hung):
        """The shortest string (from 0.3 * s) that lets a gift of size `s`
        hang from `hook` clear of everything, or None."""
        ground = 0.04 * self.d["height"]
        string = 0.3 * s
        while hook[1] - string - s >= ground:
            if self._clear(hook, hook[1] - string, s, hung):
                return string
            string += 0.15 * s
        return None

    def _clear(self, hook, top, s, hung):
        x, _, z = hook
        w = 0.42 * s
        for dy in (0.0, 0.5, 1.0):
            for dx, dz in ((0, 0), (w, 0), (-w, 0), (0, w), (0, -w)):
                if self.inside((x + dx, top - dy * s, z + dz), margin=1.05):
                    return False
        for (ox, oy, oz), string, os in hung:
            # Overlapping heights and too close side by side
            if abs((oy - string - os / 2) - (top - s / 2)) < (s + os) / 2 and \
                    math.hypot(ox - x, oz - z) < 0.6 * (s + os):
                return False
        return True


# --- Items: built hanging from (0, top, 0), `s` tall, facing `angle` ----------

def _brezn(parts, top, s, angle):
    """A Brezn: a round belly, the arms twisted twice at the top and their
    ends resting on the belly, as a tube in the plane facing out."""
    path = [(-0.55, -0.15), (-0.15, 0.3), (0.12, 0.55), (0.45, 0.75), (0.8, 0.45),
            (0.85, 0.0), (0.6, -0.5), (0.0, -0.7), (-0.6, -0.5), (-0.85, 0.0),
            (-0.8, 0.45), (-0.45, 0.75), (-0.12, 0.55), (0.15, 0.3), (0.55, -0.15)]
    side = (math.cos(angle), 0.0, -math.sin(angle))
    out = (math.sin(angle), 0.0, math.cos(angle))
    centre_y = top - 0.5 * s

    def at(x, y, depth=0.0):
        """Point (x, y) of the knot (both -1..1), `depth` towards the outside."""
        return (x * 0.55 * s * side[0] + depth * out[0], centre_y + y * 0.5 * s,
                x * 0.55 * s * side[2] + depth * out[2])

    # Where the arms cross, one passes in front of the other (twice)
    depth = {1: -0.07 * s, 2: 0.07 * s, 12: -0.07 * s, 13: 0.07 * s}
    points = [at(x, y, depth.get(i, 0.0)) for i, (x, y) in enumerate(path)]
    for p0, p1 in zip(points, points[1:]):
        parts.setdefault("brezn", []).extend(_tube(p0, p1, 0.11 * s, 0.11 * s, 6))
    for x, y in ((0.75, 0.2), (-0.75, 0.2), (0.0, -0.62), (0.45, -0.45), (-0.45, -0.45)):
        parts.setdefault("salt", []).extend(_tube(at(x, y, 0.1 * s), at(x, y, 0.13 * s),
                                                  0.03 * s, 0.0, 3))


def _coffee(parts, top, s, angle):
    """A cup with coffee in it and a handle."""
    bottom = top - s
    parts["cup"] = _revolve([(bottom, 0.28 * s), (bottom + 0.75 * s, 0.38 * s)], 8)
    parts["coffee"] = _revolve([(bottom + 0.7 * s, 0.35 * s), (bottom + 0.72 * s, 0.0)], 8)
    parts["cup"] += _handle(bottom + 0.2 * s, bottom + 0.6 * s, 0.33 * s, 0.22 * s, angle, s)


def _water(parts, top, s, angle):
    """A bottle with a blue cap."""
    bottom = top - s
    parts["bottle"] = _revolve([(bottom, 0.2 * s), (bottom + 0.6 * s, 0.2 * s),
                                (bottom + 0.78 * s, 0.09 * s), (bottom + 0.9 * s, 0.08 * s)], 7)
    parts["bottle_cap"] = _revolve([(bottom + 0.9 * s, 0.095 * s), (bottom + s, 0.095 * s),
                                    (bottom + s, 0.0)], 7)


def _beer(parts, top, s, angle):
    """A Maß: a golden mug with foam on top and a handle."""
    bottom = top - s
    parts["beer"] = _revolve([(bottom, 0.32 * s), (bottom + 0.78 * s, 0.32 * s)], 8)
    parts["foam"] = _revolve([(bottom + 0.76 * s, 0.35 * s), (bottom + 0.9 * s, 0.3 * s),
                              (bottom + 0.97 * s, 0.0)], 8)
    parts["glass"] = _handle(bottom + 0.15 * s, bottom + 0.65 * s, 0.32 * s, 0.25 * s, angle, s)


def _handle(y0, y1, r, reach, angle, s):
    """A squared-off handle on the cup's right, from y0 to y1."""
    side = (math.cos(angle), 0.0, -math.sin(angle))
    p = lambda dist, y: (side[0] * dist, y, side[2] * dist)
    a, b, c, e = p(r * 0.9, y1), p(r + reach, y1), p(r + reach, y0), p(r * 0.9, y0)
    w = 0.06 * s
    return _tube(a, b, w, w, 5) + _tube(b, c, w, w, 5) + _tube(c, e, w, w, 5)


SHAPES = {"brezn": _brezn, "coffee": _coffee, "water": _water, "beer": _beer}
assert set(SHAPES) == set(ITEMS), "every item in gifts.py needs a shape here"


def _swing(axis, degrees, phase):
    """Rotation keys swinging ±`degrees` around `axis` every SWING_S, looping."""
    steps = 12 * round(LOOP_S / SWING_S)
    times, values = [], []
    for i in range(steps + 1):
        t = LOOP_S * i / steps
        a = math.radians(degrees) * math.sin(2 * math.pi * (t / SWING_S + phase))
        s, c = math.sin(a / 2), math.cos(a / 2)
        times.append(t)
        values.append((axis[0] * s, axis[1] * s, axis[2] * s, c))
    return {"path": "rotation", "interpolation": "LINEAR", "times": times, "values": values}
