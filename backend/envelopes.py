"""Low-poly envelopes pinned to a tree's trunk: up to three, for unread
messages (the app decides how many). Cream envelopes are notes on the tree
for everyone; red ones (with a gold seal and "ONLY FOR YOU" written on them)
are personal messages for you.

`envelope_nodes(d, count)` returns extra glTF nodes for scripts/stylize._to_glb,
in the same flat-shaded style as the tree. `d` is the dict from
scripts/stylize._dimensions; the envelopes follow the trunk's taper and are
stacked on the bare trunk between the ground and the crown, each in its own
slice (so they never cut through each other), a little turned and tilted.
"""

import math

from scripts.stylize import _facing

MAX_ENVELOPES = 3

COLORS = {"paper": "#fbf6e9", "paper_shade": "#e8dcc0", "flap": "#efe4cb", "seal": "#d9534f",
          # Personal messages
          "red_paper": "#d64545", "red_paper_shade": "#a83232", "red_flap": "#e8685e",
          "red_seal": "#f2c14e", "red_text": "#fff4d6",
          # The tree's own posts (activity suggestions)
          "green_paper": "#5e9e5a", "green_paper_shade": "#3f7a3d", "green_flap": "#7bb873",
          "green_seal": "#f6ebd3"}

# Per envelope: turn around the trunk (radians, 0 = facing the camera's start
# position) and tilt (degrees), like they were pinned on in a hurry
SPOTS = ((0.0, -6), (0.35, 8), (-0.3, -4))


def envelope_nodes(d, count, personal=0, tree=0):
    """Extra nodes for _to_glb: [{"name", "parts"}] with `count` cream envelopes,
    `personal` red ones and `tree` green ones (the tree's own posts); together
    0..3, red first, then green, at the front spots."""
    if min(count, personal, tree) < 0 or count + personal + tree > MAX_ENVELOPES:
        raise ValueError(f"envelopes must be between 0 and {MAX_ENVELOPES} in all")
    parts = {name: [] for name in COLORS}
    kinds = ["red"] * personal + ["green"] * tree + [""] * count
    count = len(kinds)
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
            _envelope(parts, y, _trunk_radius(d, y), angle, math.radians(tilt), width,
                      kind=kinds[i])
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


def _envelope(parts, y, trunk_r, angle, tilt, width, kind=""):
    """`kind`: "" (cream), "red" or "green"."""
    red = kind == "red"
    c = f"{kind}_" if kind else ""  # colour names (see COLORS)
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
    parts[c + "paper"] += quad(tl, tr, br, bl, out)
    # Thin paper edges
    neg = lambda v: tuple(-c for c in v)
    parts[c + "paper_shade"] += (quad(tl, tr, btr, btl, up) + quad(bl, br, bbr, bbl, neg(up))
                             + quad(tl, bl, bbl, btl, neg(right)) + quad(tr, br, bbr, btr, right))
    # The back, so the envelope doesn't vanish when seen from behind the trunk
    parts[c + "paper_shade"] += quad(btl, btr, bbr, bbl, neg(out))
    # The flap: a V from the top corners down to the middle, just in front
    e = depth * 0.15
    tip = at(0, -0.05, f + e)
    parts[c + "flap"] += [_facing((at(-1, 1, f + e), at(1, 1, f + e), tip), out)]
    # Red seal where the flap closes
    s, sh = 0.13, 0.13 * width / height  # a diamond that looks square
    parts[c + "seal"] += [_facing((at(0, -0.05 + sh, f + 2 * e), at(s, -0.05, f + 2 * e),
                               at(0, -0.05 - sh, f + 2 * e)), out),
                      _facing((at(0, -0.05 + sh, f + 2 * e), at(0, -0.05 - sh, f + 2 * e),
                               at(-s, -0.05, f + 2 * e)), out)]
    if red:
        # "ONLY FOR YOU" under the flap, in bold strokes (2 lines)
        _write(parts["red_text"], ["ONLY", "FOR YOU"], width, height,
               lambda x, y: at(2 * x / width, 2 * y / height, f + e), out)


# --- Lettering ------------------------------------------------------------------

# Block letters as strokes in a 1 x 1 cell (x right, y up); only what we write
LETTERS = {
    "O": [[(0.25, 0), (0.75, 0), (1, 0.25), (1, 0.75), (0.75, 1), (0.25, 1), (0, 0.75),
           (0, 0.25), (0.25, 0)]],
    "N": [[(0, 0), (0, 1), (1, 0), (1, 1)]],
    "L": [[(0, 1), (0, 0), (0.9, 0)]],
    "Y": [[(0, 1), (0.5, 0.5), (1, 1)], [(0.5, 0.5), (0.5, 0)]],
    "F": [[(0.95, 1), (0, 1), (0, 0)], [(0, 0.55), (0.75, 0.55)]],
    "R": [[(0, 0), (0, 1), (0.7, 1), (1, 0.82), (1, 0.68), (0.7, 0.5), (0, 0.5)],
          [(0.5, 0.5), (1, 0)]],
    "U": [[(0, 1), (0, 0.25), (0.25, 0), (0.75, 0), (1, 0.25), (1, 1)]],
}


def _write(out, lines, width, height, at, normal):
    """Strokes of `lines` (centred, top line first) into `out`, on the lower
    part of an envelope `width` x `height`; `at(x, y)` maps metres from the
    envelope's centre to a point on its front."""
    char_h, char_w = 0.075 * width, 0.055 * width
    gap, space, stroke = 0.02 * width, 0.035 * width, 0.014 * width
    line_gap = 0.025 * width
    bottom = -0.425 * height  # leave a margin at the bottom edge
    for row, text in enumerate(reversed(lines)):
        y0 = bottom + row * (char_h + line_gap)
        advance = [space if ch == " " else char_w for ch in text]
        x = -(sum(advance) + gap * (len(text) - 1)) / 2
        for ch, w in zip(text, advance):
            for path in LETTERS.get(ch, []):
                points = [(x + px * char_w, y0 + py * char_h) for px, py in path]
                for p0, p1 in zip(points, points[1:]):
                    out += _stroke(p0, p1, stroke, at, normal)
            x += w + gap


def _stroke(p0, p1, w, at, normal):
    """A flat bar from p0 to p1 (2D, metres), `w` wide, a little longer at
    both ends so joints look solid."""
    (x0, y0), (x1, y1) = p0, p1
    length = math.hypot(x1 - x0, y1 - y0) or 1.0
    dx, dy = (x1 - x0) / length * w / 2, (y1 - y0) / length * w / 2
    nx, ny = -dy, dx
    a = at(x0 - dx + nx, y0 - dy + ny)
    b = at(x1 + dx + nx, y1 + dy + ny)
    c = at(x1 + dx - nx, y1 + dy - ny)
    e = at(x0 - dx - nx, y0 - dy - ny)
    return [_facing((a, b, c), normal), _facing((a, c, e), normal)]
