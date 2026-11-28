"""Low-poly envelopes pinned to a tree's trunk: one, two or three, for unread
messages on the tree's wall (the app decides how many).

`envelope_nodes(d, count)` returns extra glTF nodes for scripts/stylize._to_glb,
in the same flat-shaded style as the tree. `d` is the dict from
scripts/stylize._dimensions; the envelopes follow the trunk's taper and are
stacked on the bare trunk between the ground and the crown, each in its own
slice (so they never cut through each other), a little turned and tilted.
"""

import math

from scripts.stylize import _facing

MAX_ENVELOPES = 3

COLORS = {"paper": "#fbf6e9", "paper_shade": "#e8dcc0", "flap": "#efe4cb", "seal": "#d9534f"}

# Per envelope: turn around the trunk (radians, 0 = facing the camera's start
# position) and tilt (degrees), like they were pinned on in a hurry
SPOTS = ((0.0, -6), (0.35, 8), (-0.3, -4))


def envelope_nodes(d, count):
    """Extra nodes for _to_glb: [{"name", "parts"}] with `count` envelopes (0..3)."""
    if not 0 <= count <= MAX_ENVELOPES:
        raise ValueError(f"envelopes must be between 0 and {MAX_ENVELOPES}")
    parts = {name: [] for name in COLORS}
    if count:
        # Big enough to read on a whole-tree view (like a cartoon notice), but
        # all of them must fit on the bare trunk below the crown
        bare = 0.85 * d["base"]
        slot = bare / count
        # Tilted, an envelope is taller than 0.66 * width; leave a gap anyway
        tilt = math.radians(max(abs(t) for _, t in SPOTS))
        fit = 0.9 * slot / (0.66 * math.cos(tilt) + math.sin(tilt))
        width = min(max(3.5 * d["trunk_r"], 0.11 * d["height"]), fit)
        for i, (angle, tilt) in enumerate(SPOTS[:count]):
            y = 0.08 * d["base"] + slot * (i + 0.5)
            _envelope(parts, y, _trunk_radius(d, y), angle, math.radians(tilt), width)
    return [{"name": "envelopes", "parts": [(tris, name, {}) for name, tris in parts.items() if tris]}]


def _trunk_radius(d, y):
    """The trunk profile used by build_stylized_glb, at height y."""
    r, h = d["trunk_r"], d["height"]
    top = d["base"] + 0.5 * d["crown_h"]
    profile = [(0.0, r * 1.4), (0.04 * h, r), (top, r * 0.55)]
    for (y0, r0), (y1, r1) in zip(profile, profile[1:]):
        if y <= y1:
            return r0 + (r1 - r0) * max(0.0, (y - y0) / (y1 - y0))
    return profile[-1][1]


def _envelope(parts, y, trunk_r, angle, tilt, width):
    height = 0.66 * width
    depth = 0.06 * width
    out = (math.sin(angle), 0.0, math.cos(angle))  # away from the trunk
    side = (math.cos(angle), 0.0, -math.sin(angle))
    # Tilted a little in its own plane, like it was pinned on in a hurry
    right = (math.cos(tilt) * side[0], math.sin(tilt), math.cos(tilt) * side[2])
    up = (-math.sin(tilt) * side[0], math.cos(tilt), -math.sin(tilt) * side[2])
    centre = (out[0] * (trunk_r + depth), y, out[2] * (trunk_r + depth))

    def at(u, v, w=0.0):
        """Point at (u, v) across/up the envelope, w out of its front face."""
        return tuple(c + u * width / 2 * r + v * height / 2 * p + w * o
                     for c, r, p, o in zip(centre, right, up, out))

    def quad(a, b, c, e, normal):
        return [_facing((a, b, c), normal), _facing((a, c, e), normal)]

    f = depth / 2
    tl, tr, br, bl = at(-1, 1, f), at(1, 1, f), at(1, -1, f), at(-1, -1, f)
    btl, btr, bbr, bbl = at(-1, 1, -f), at(1, 1, -f), at(1, -1, -f), at(-1, -1, -f)
    parts["paper"] += quad(tl, tr, br, bl, out)
    # Thin paper edges
    neg = lambda v: tuple(-c for c in v)
    parts["paper_shade"] += (quad(tl, tr, btr, btl, up) + quad(bl, br, bbr, bbl, neg(up))
                             + quad(tl, bl, bbl, btl, neg(right)) + quad(tr, br, bbr, btr, right))
    # The back, so the envelope doesn't vanish when seen from behind the trunk
    parts["paper_shade"] += quad(btl, btr, bbr, bbl, neg(out))
    # The flap: a V from the top corners down to the middle, just in front
    e = depth * 0.15
    tip = at(0, -0.05, f + e)
    parts["flap"] += [_facing((at(-1, 1, f + e), at(1, 1, f + e), tip), out)]
    # Red seal where the flap closes
    s, sh = 0.13, 0.13 * width / height  # a diamond that looks square
    parts["seal"] += [_facing((at(0, -0.05 + sh, f + 2 * e), at(s, -0.05, f + 2 * e),
                               at(0, -0.05 - sh, f + 2 * e)), out),
                      _facing((at(0, -0.05 + sh, f + 2 * e), at(0, -0.05 - sh, f + 2 * e),
                               at(-s, -0.05, f + 2 * e)), out)]
