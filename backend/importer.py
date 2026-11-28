"""Import the TreeML CSV dataset and attach matching .glb models.

CSV layout (1169 columns per tree):
- scalar measurements, mapped to Tree columns via CSV_COLUMNS
- crown{W,E,N,S}_{0..85}d_m_: crown outline, 72 radii around the trunk
- cr_{02..30}m{E,N,W,S}[_{5..85}d]_m_: crown radius per 2 m height slice, 72 per slice

Each direction plus its angle offset is turned into an azimuth with
E = 0°, N = 90°, W = 180°, S = 270° (5° steps). This convention is inferred
from the column names; verify it against a rendered model.
"""

import csv
import math
import os
import re

from db import Tree, db

CSV_COLUMNS = {
    "location.latitude": "latitude",
    "location.longitude": "longitude",
    "location.altitude": "altitude",
    "location.x": "local_x",
    "location.y": "local_y",
    "location.z": "local_z",
    "treeHeight_m_": "height",
    "DBH_m_": "dbh",
    "crownStartHeight_m_": "crown_start_height",
    "crownDiameterMax_m_": "crown_diameter_max",
    "crownProjectionArea_m2_": "crown_projection_area",
    "totalVolume_L_": "total_volume",
    "trunkCylVolume_L_": "trunk_volume",
    "crownCylVolume_L_": "crown_volume",
}

DIRECTION_DEG = {"E": 0, "N": 90, "W": 180, "S": 270}
AZIMUTHS = list(range(0, 360, 5))
SLICE_RE = re.compile(r"^cr_(\d+)m([ENWS])(?:_(\d+)d)?_m_$")
OUTLINE_RE = re.compile(r"^crown([ENWS])_(\d+)d_m_$")


def _float(value):
    try:
        f = float(value)
    except (TypeError, ValueError):
        return None  # '', 'NA', ...
    return f if math.isfinite(f) else None  # NaN/inf are not valid JSON


def _crown_layout(header):
    """Map column indexes to (height index, azimuth index) and outline azimuth index."""
    heights = sorted({int(m.group(1)) for h in header if (m := SLICE_RE.match(h))})
    slices, outline = {}, {}
    for i, h in enumerate(header):
        if m := SLICE_RE.match(h):
            az = DIRECTION_DEG[m.group(2)] + int(m.group(3) or 0)
            slices[i] = (heights.index(int(m.group(1))), az // 5)
        elif m := OUTLINE_RE.match(h):
            outline[i] = (DIRECTION_DEG[m.group(1)] + int(m.group(2))) // 5
    return heights, slices, outline


def _crown_profile(row, heights, slices, outline):
    radii = [[None] * len(AZIMUTHS) for _ in heights]
    for i, (h, a) in slices.items():
        v = _float(row[i])
        radii[h][a] = None if v is None else round(v, 3)  # mm precision
    outline_m = [None] * len(AZIMUTHS)
    for i, a in outline.items():
        v = _float(row[i])
        outline_m[a] = None if v is None else round(v, 3)
    if all(v is None for r in radii for v in r) and all(v is None for v in outline_m):
        return None
    return {"heights_m": heights, "azimuths_deg": AZIMUTHS,
            "radii_m": radii, "outline_m": outline_m}


def _find_models(models_dir):
    """Map treeID -> .glb filename, for files named '<treeID>.glb' or '<treeID>_<suffix>.glb'."""
    models = {}
    for name in os.listdir(models_dir) if os.path.isdir(models_dir) else []:
        if name.lower().endswith(".glb"):
            stem = name[:-4]
            models.setdefault(stem, name)
            models.setdefault(stem.rsplit("_", 1)[0], name)
    return models


def link_models(models_dir):
    """Sync Tree.model_path with the .glb files in models_dir (does not commit).

    Links every tree that has a matching file and clears paths whose file no
    longer exists. Returns (trees with a model, paths cleared).
    """
    models = _find_models(models_dir)
    linked = cleared = 0
    for tree in Tree.query.filter(Tree.tree_code.isnot(None) | Tree.model_path.isnot(None)):
        path = models.get(tree.tree_code)
        if path is None and tree.model_path and os.path.isfile(os.path.join(models_dir, tree.model_path)):
            path = tree.model_path  # keep a manually set path whose file exists
        if tree.model_path and path is None:
            cleared += 1
        tree.model_path = path
        linked += path is not None
    return linked, cleared


def import_csv(csv_path, models_dir):
    """Insert or update trees from the CSV (matched by treeID). Returns (created, updated, models)."""
    existing = {t.tree_code: t for t in Tree.query.filter(Tree.tree_code.isnot(None))}
    created = updated = 0

    with open(csv_path, newline="") as f:
        reader = csv.reader(f)
        header = next(reader)
        col = {h: i for i, h in enumerate(header)}
        layout = _crown_layout(header)

        for row in reader:
            code = row[col["treeID"]].strip()
            if not code:
                continue
            tree = existing.get(code)
            if tree is None:
                tree = existing[code] = Tree(tree_code=code)
                db.session.add(tree)
                created += 1
            else:
                updated += 1

            tree.project_id = row[col["projectID"]].strip() or None
            tree.type = row[col["botanical_name"]].strip() or None
            for csv_name, attr in CSV_COLUMNS.items():
                setattr(tree, attr, _float(row[col[csv_name]]))
            tree.crown_profile = _crown_profile(row, *layout)

    db.session.flush()  # new trees must be visible to link_models' query
    linked, _ = link_models(models_dir)
    db.session.commit()
    return created, updated, linked
