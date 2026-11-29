"""Low-poly songbirds that now and then visit a stylized tree (not in winter).

`bird_nodes(d, clumps, rng)` returns extra glTF nodes for
scripts/stylize._to_glb, in the same flat-shaded style as the tree. `d` is the
dict from scripts/stylize._dimensions and `clumps` the crown's leaf clumps
((x, y, z), (rx, ry, rz), sunny); without clumps the crown is a stack of cone
tiers (conifers). Once per loop of the model's animation (LOOP_S) one or two
birds fly in from outside, flapping, sit on top of the crown for a while,
look around and fly off again. In between they are hidden (scale 0), so the
tree is mostly on its own.

A bird looks along +Z with Y up; each wing is a child node that flaps around
its shoulder.
"""

import math

from gift_scene import _Crown
from scripts.stylize import _clump, _octahedron, _tube
from weather_scene import LOOP_S

COLORS = {
    "robin_back": "#8a6a4a", "robin_breast": "#f07a3a",
    "tit_back": "#3f86d6", "tit_breast": "#f6d33c",
    "sparrow_back": "#9b7350", "sparrow_breast": "#e7d7b8",
    "beak": "#f2a93b", "eye": "#1b1b1b", "leg": "#5a4632",
}
SPECIES = ("robin", "tit", "sparrow")

FLY_S = 2.6  # flying in, and again flying off
FLAP_HZ = 6.0
FLAP_DEG = 55


def bird_nodes(d, clumps, rng):
    """Extra nodes for _to_glb: one or two birds visiting during each loop."""
    size = 0.09 * d["height"]  # body length; storybook-big, so it is seen
    perches = _perches(d, clumps, size)
    rng.shuffle(perches)
    perches.sort(key=lambda p: -p[1])
    perches = perches[:max(2, len(perches) // 2)]  # the upper half of the crown
    rng.shuffle(perches)
    nodes = []
    for i in range(rng.choice((1, 2))):
        perch = _pick(perches, nodes, size)
        if perch is None:
            break
        arrive = 3.0 + i * 21.0 + rng.uniform(0.0, 4.0)
        sit = rng.uniform(8.0, 12.0)
        species = rng.choice(SPECIES)
        nodes.append(_bird(f"bird_{i}_{species}", species, d, perch, size, arrive, sit, rng))
    return nodes


def _perches(d, clumps, size):
    """Spots on top of the leaves: the tops of clumps nothing grows over, or
    the tip and upper rims of a conifer's tiers. Each is where the bird's feet
    are."""
    spots = []
    for (x, y, z), (rx, ry, rz), _ in clumps:
        # A little into the faceted top, so the feet touch the leaves
        top = (x, y + 0.86 * ry, z)
        above = (x, top[1] + 0.9 * size, z)
        if not any(((above[0] - cx) / qx) ** 2 + ((above[1] - cy) / qy) ** 2
                   + ((above[2] - cz) / qz) ** 2 < 1
                   for (cx, cy, cz), (qx, qy, qz), _ in clumps):
            spots.append(top)
    tiers = [] if clumps else _Crown(d, (), False).tiers
    if tiers:
        y0, r, h = tiers[-1]
        spots.append((0.0, y0 + 0.97 * h, 0.0))  # the very tip
    for y0, r, h in tiers[-2:]:
        rho = 0.75 * r
        spots += [(rho * math.sin(a), y0 + h * (1 - rho / r) + 0.02 * h, rho * math.cos(a))
                  for a in (j * math.tau / 8 for j in range(8))]
    return spots


def _pick(perches, birds, size):
    taken = [b["perch"] for b in birds]
    for p in perches:
        if all(math.dist(p, t) > 4 * size for t in taken):
            return p
    return None


def _bird(name, species, d, perch, size, arrive, sit, rng):
    s = size
    body = {
        f"{species}_back": _clump((0.0, 0.0, -0.05 * s), (0.27 * s, 0.25 * s, 0.5 * s), rng, 1)
        + _clump((0.0, 0.24 * s, 0.33 * s), (0.2 * s, 0.19 * s, 0.2 * s), rng, 1)
        + _double([(0.0, 0.06 * s, -0.4 * s), (-0.16 * s, 0.16 * s, -0.88 * s),
                   (0.16 * s, 0.16 * s, -0.88 * s)]),
        f"{species}_breast": _clump((0.0, -0.06 * s, 0.17 * s), (0.22 * s, 0.2 * s, 0.3 * s), rng, 1),
        "beak": _tube((0.0, 0.22 * s, 0.5 * s), (0.0, 0.2 * s, 0.7 * s), 0.06 * s, 0.006 * s, 4),
        "eye": _octahedron((0.13 * s, 0.29 * s, 0.43 * s), (0.035 * s,) * 3)
        + _octahedron((-0.13 * s, 0.29 * s, 0.43 * s), (0.035 * s,) * 3),
        "leg": _tube((0.07 * s, -0.2 * s, 0.05 * s), (0.07 * s, -0.4 * s, 0.08 * s), 0.025 * s, 0.02 * s, 4)
        + _tube((-0.07 * s, -0.2 * s, 0.05 * s), (-0.07 * s, -0.4 * s, 0.08 * s), 0.025 * s, 0.02 * s, 4),
    }
    feet = 0.4 * s  # from the body's centre down to its toes
    seat = (perch[0], perch[1] + feet, perch[2])

    # From outside the crown, on the side the perch is on, and back out again
    out = math.atan2(perch[0], perch[2]) if math.hypot(perch[0], perch[2]) > 1e-6 \
        else rng.uniform(-math.pi, math.pi)
    far = 1.6 * d["crown_r"] + 0.6 * d["crown_h"]
    come = out + rng.uniform(-1.0, 1.0)
    go = out + rng.uniform(-1.0, 1.0)
    start = (far * math.sin(come), seat[1] + 0.5 * d["crown_h"], far * math.cos(come))
    end = (far * math.sin(go), seat[1] + 0.7 * d["crown_h"], far * math.cos(go))
    land, leave = arrive + FLY_S, arrive + FLY_S + sit
    gone = leave + FLY_S

    times, places, turns = [], [], []

    def fly(t0, a, b, landing):
        # A curve that swoops: high in the air, low over the perch
        lift = (0.0, 0.35 * d["crown_h"] if landing else 0.15 * d["crown_h"], 0.0)
        mid = tuple((p + q) / 2 + l for p, q, l in zip(a, b, lift))
        steps = 14
        for k in range(steps + 1):
            u = k / steps
            p = tuple((1 - u) ** 2 * p0 + 2 * u * (1 - u) * p1 + u * u * p2
                      for p0, p1, p2 in zip(a, mid, b))
            dx, dz = (2 * (1 - u) * (p1 - p0) + 2 * u * (p2 - p1)
                      for p0, p1, p2 in ((a[0], mid[0], b[0]), (a[2], mid[2], b[2])))
            times.append(t0 + u * FLY_S)
            places.append(p)
            turns.append(math.atan2(dx, dz))

    fly(arrive, start, seat, True)
    # Sitting: turns side-on to look around, then the other way
    look = out + math.pi / 2 * rng.choice((-1, 1))
    for t, yaw in ((land + 0.5, look), (land + sit * 0.45, look),
                   (land + sit * 0.45 + 0.3, look + math.pi * 0.8), (leave - 0.4, look + math.pi * 0.8)):
        times.append(t)
        places.append(seat)
        turns.append(yaw)
    fly(leave, seat, end, False)
    # Fix the curve's headings across the turns (no spinning the long way round)
    for k in range(1, len(turns)):
        while turns[k] - turns[k - 1] > math.pi:
            turns[k] -= math.tau
        while turns[k] - turns[k - 1] < -math.pi:
            turns[k] += math.tau
    keys = [(0.0, start, turns[0])] if arrive > 0 else []
    keys += list(zip(times, places, turns))
    keys.append((LOOP_S, end, turns[-1]))
    keys = _increasing(keys)

    flying = [(arrive, land), (leave, gone)]
    wings = [_wing(f"{name}_wing_{side_name}", species, s, side, flying)
             for side, side_name in ((1, "right"), (-1, "left"))]
    return {
        "name": name, "perch": perch, "translation": seat, "scale": (0.0, 0.0, 0.0),
        "parts": [(tris, part, {}) for part, tris in body.items()],
        "children": wings,
        "animation": [
            {"path": "translation", "interpolation": "LINEAR",
             "times": [t for t, _, _ in keys], "values": [p for _, p, _ in keys]},
            {"path": "rotation", "interpolation": "LINEAR",
             "times": [t for t, _, _ in keys], "values": [_yaw(a) for _, _, a in keys]},
            # Only there while visiting
            {"path": "scale", "interpolation": "STEP",
             "times": [0.0, arrive, gone, LOOP_S],
             "values": [(0.0, 0.0, 0.0), (1.0, 1.0, 1.0), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0)]},
        ],
    }


def _wing(name, species, s, side, flying):
    """A flat wing on the right (side 1) or left (-1), flapping while flying
    and folded back along the body while sitting."""
    shape = [(0.0, 0.0, 0.22 * s), (side * 0.55 * s, 0.0, 0.06 * s),
             (side * 0.66 * s, 0.0, -0.22 * s), (0.0, 0.0, -0.32 * s)]
    tris = _double([shape[0], shape[1], shape[2]]) + _double([shape[0], shape[2], shape[3]])
    folded = _mul(_axis((0.0, 1.0, 0.0), side * math.radians(78)),
                  _axis((0.0, 0.0, 1.0), -side * math.radians(25)))
    times, values = [0.0], [folded]
    for t0, t1 in flying:
        n = round((t1 - t0) * FLAP_HZ * 4)  # four keys per beat
        for k in range(n + 1):
            t = t0 + (t1 - t0) * k / n
            a = math.radians(FLAP_DEG) * math.sin(math.tau * FLAP_HZ * (t - t0))
            times.append(t)
            values.append(_axis((0.0, 0.0, 1.0), side * a))
        times.append(t1 + 0.25)
        values.append(folded)
    times.append(LOOP_S)
    values.append(folded)
    keys = _increasing(list(zip(times, values)))
    return {"name": name, "translation": (side * 0.2 * s, 0.12 * s, 0.0),
            "parts": [(tris, f"{species}_back", {})],
            "animation": {"path": "rotation", "interpolation": "LINEAR",
                          "times": [t for t, _ in keys], "values": [v for _, v in keys]}}


def _double(tri):
    """A triangle seen from both sides."""
    return [tuple(tri), (tri[0], tri[2], tri[1])]


def _increasing(keys):
    """Keys in time order without two at the same moment (the later one wins)."""
    out = []
    for key in sorted(keys, key=lambda k: k[0]):
        if out and key[0] - out[-1][0] < 1e-3:
            out[-1] = key
        else:
            out.append(key)
    return out


def _yaw(angle):
    return _axis((0.0, 1.0, 0.0), angle)


def _axis(axis, angle):
    s = math.sin(angle / 2)
    return (axis[0] * s, axis[1] * s, axis[2] * s, math.cos(angle / 2))


def _mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz)

