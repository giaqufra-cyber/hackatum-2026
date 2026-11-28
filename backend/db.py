"""Database models and helpers for trees and their 3D branch structure.

Branches are stored as an adjacency list: every branch points to its parent
branch (None for the trunk). A whole tree is loaded with a single query and
nested in Python.
"""

import math

from flask_sqlalchemy import SQLAlchemy
from werkzeug.security import check_password_hash, generate_password_hash

db = SQLAlchemy()

EARTH_RADIUS_M = 6_371_000


class User(db.Model):
    __tablename__ = "users"

    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(80), unique=True, nullable=False, index=True)
    password_hash = db.Column(db.String(255), nullable=False)
    created_at = db.Column(db.DateTime, server_default=db.func.now())

    trees = db.relationship("Tree", back_populates="owner")

    def set_password(self, password):
        # pbkdf2 instead of werkzeug's default scrypt, which macOS system Python lacks
        self.password_hash = generate_password_hash(password, method="pbkdf2:sha256")

    def check_password(self, password):
        return check_password_hash(self.password_hash, password)

    def to_dict(self):
        return {"id": self.id, "username": self.username}


class Tree(db.Model):
    __tablename__ = "trees"
    __table_args__ = (db.Index("ix_trees_lat_lon", "latitude", "longitude"),)

    id = db.Column(db.Integer, primary_key=True)
    type = db.Column(db.String(100), nullable=False, index=True)  # annotated species/type
    latitude = db.Column(db.Float)
    longitude = db.Column(db.Float)
    height = db.Column(db.Float)  # metres
    notes = db.Column(db.Text)
    owner_id = db.Column(db.Integer, db.ForeignKey("users.id"), index=True)

    owner = db.relationship("User", back_populates="trees")
    branches = db.relationship(
        "Branch", back_populates="tree", cascade="all, delete-orphan", lazy="select"
    )

    def to_dict(self, include_branches=False):
        data = {
            "id": self.id,
            "type": self.type,
            "latitude": self.latitude,
            "longitude": self.longitude,
            "height": self.height,
            "notes": self.notes,
            "owner_id": self.owner_id,
        }
        if include_branches:
            data["branches"] = build_branch_tree(self.branches)
        return data


class Branch(db.Model):
    __tablename__ = "branches"

    id = db.Column(db.Integer, primary_key=True)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id"), nullable=False, index=True)
    parent_id = db.Column(db.Integer, db.ForeignKey("branches.id"), index=True)

    # 3D segment in tree-local coordinates (metres, origin at trunk base)
    start_x = db.Column(db.Float, nullable=False)
    start_y = db.Column(db.Float, nullable=False)
    start_z = db.Column(db.Float, nullable=False)
    end_x = db.Column(db.Float, nullable=False)
    end_y = db.Column(db.Float, nullable=False)
    end_z = db.Column(db.Float, nullable=False)
    radius = db.Column(db.Float)

    tree = db.relationship("Tree", back_populates="branches")

    def to_dict(self):
        return {
            "id": self.id,
            "parent_id": self.parent_id,
            "start": [self.start_x, self.start_y, self.start_z],
            "end": [self.end_x, self.end_y, self.end_z],
            "radius": self.radius,
        }


def haversine_m(lat1, lon1, lat2, lon2):
    """Great-circle distance between two points in metres."""
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(a))


def trees_within(lat, lon, radius_m, query=None):
    """Return (tree, distance_m) pairs within `radius_m` of a point, nearest first.

    A bounding box on the indexed lat/lon columns narrows the candidates in SQL,
    then the exact haversine distance filters them in Python. `query` lets callers
    pass a pre-filtered query (e.g. by type). To move to PostGIS, replace only
    this function's body with ST_DWithin.
    """
    dlat = math.degrees(radius_m / EARTH_RADIUS_M)
    dlon = dlat / max(math.cos(math.radians(lat)), 1e-12)
    query = (query or Tree.query).filter(
        Tree.latitude.between(lat - dlat, lat + dlat),
        Tree.longitude.between(lon - dlon, lon + dlon),
    )
    hits = ((t, haversine_m(lat, lon, t.latitude, t.longitude)) for t in query)
    return sorted((h for h in hits if h[1] <= radius_m), key=lambda h: h[1])


def build_branch_tree(branches):
    """Turn a flat list of Branch rows into nested dicts with `children`."""
    nodes = {b.id: {**b.to_dict(), "children": []} for b in branches}
    roots = []
    for node in nodes.values():
        parent = nodes.get(node["parent_id"])
        (parent["children"] if parent else roots).append(node)
    return roots


def create_tree(data, owner=None):
    """Create a tree from a dict; `branches` may be nested via `children`.

    Example:
        {"type": "oak", "branches": [{"start": [0,0,0], "end": [0,0,3],
          "radius": 0.3, "children": [...]}]}
    """
    tree = Tree(
        type=data["type"],
        latitude=data.get("latitude"),
        longitude=data.get("longitude"),
        height=data.get("height"),
        notes=data.get("notes"),
        owner=owner,
    )
    db.session.add(tree)

    def add_branches(items, parent):
        for item in items:
            (sx, sy, sz), (ex, ey, ez) = item["start"], item["end"]
            branch = Branch(
                tree=tree,
                start_x=sx, start_y=sy, start_z=sz,
                end_x=ex, end_y=ey, end_z=ez,
                radius=item.get("radius"),
            )
            db.session.add(branch)
            db.session.flush()  # assigns branch.id so children can reference it
            if parent is not None:
                branch.parent_id = parent.id
            add_branches(item.get("children", []), branch)

    add_branches(data.get("branches", []), None)
    db.session.commit()
    return tree
