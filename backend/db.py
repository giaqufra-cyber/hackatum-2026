"""Database models and helpers for users and trees.

Scalar tree measurements are regular columns. The crown shape (radii per height
slice and azimuth) is a JSON column, and 3D models live as .glb files on disk
with only their path stored here.
"""

import math

import sqlite3

from flask_sqlalchemy import SQLAlchemy
from sqlalchemy import event
from sqlalchemy.engine import Engine
from werkzeug.security import check_password_hash, generate_password_hash

db = SQLAlchemy()


@event.listens_for(Engine, "connect")
def _enforce_foreign_keys(connection, _record):
    """SQLite ignores foreign keys unless asked, per connection: then a row
    could point at a tree or user that no longer exists (or, once its id is
    reused, at another one). With this, deletes cascade as declared below and
    dangling references are refused."""
    if isinstance(connection, sqlite3.Connection):
        connection.execute("PRAGMA foreign_keys=ON")

EARTH_RADIUS_M = 6_371_000
PROFILE_PICTURES = tuple(f"profile_{number:02d}.jpg" for number in range(1, 11))

# Numeric Tree columns that clients may set and that every response includes
MEASUREMENT_FIELDS = (
    "latitude", "longitude", "altitude",  # WGS84 degrees / metres
    "local_x", "local_y", "local_z",      # project-local scan coordinates (metres)
    "height", "dbh", "crown_start_height", "crown_diameter_max",  # metres
    "crown_projection_area",              # m²
    "total_volume", "trunk_volume", "crown_volume",  # litres
)


class User(db.Model):
    __tablename__ = "users"

    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(80), unique=True, nullable=False, index=True)
    password_hash = db.Column(db.String(255), nullable=False)
    is_admin = db.Column(db.Boolean, nullable=False, default=False, server_default=db.false())
    created_at = db.Column(db.DateTime, server_default=db.func.now())
    # A user adopts at most one tree; a tree can be adopted by many users
    adopted_tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="SET NULL"),
                                index=True)
    adopted_at = db.Column(db.DateTime)

    trees = db.relationship("Tree", back_populates="owner", foreign_keys="Tree.owner_id")
    adopted_tree = db.relationship("Tree", back_populates="adopters", foreign_keys=[adopted_tree_id])
    messages = db.relationship("Message", back_populates="author", cascade="all, delete-orphan",
                               foreign_keys="Message.author_id")
    received_messages = db.relationship("Message", back_populates="recipient",
                                        cascade="all, delete-orphan",
                                        foreign_keys="Message.recipient_id")
    tree_memories = db.relationship("TreeMemory", back_populates="user", cascade="all, delete-orphan")
    # Deleting a user keeps their gifts and claims (author/claimer becomes NULL)
    gifts = db.relationship("Gift", back_populates="author")
    claims = db.relationship("Claim", back_populates="user")
    note_reads = db.relationship("NoteRead", back_populates="user", cascade="all, delete-orphan")
    note_notifications = db.relationship("NoteNotification", cascade="all, delete-orphan")

    notifications = db.relationship("Notification", foreign_keys="Notification.user_id", back_populates="recipient", cascade="all, delete-orphan")
    acted_notifications = db.relationship("Notification", foreign_keys="Notification.actor_id", back_populates="actor", cascade="all, delete-orphan")

    @classmethod
    def by_name(cls, username):
        """The user called `username`, ignoring upper/lower case ("alice"
        finds "Alice"), or None."""
        return cls.query.filter(db.func.lower(cls.username) == username.strip().lower()).first()

    def set_password(self, password):
        # pbkdf2 instead of werkzeug's default scrypt, which macOS system Python lacks
        self.password_hash = generate_password_hash(password, method="pbkdf2:sha256")

    def check_password(self, password):
        return check_password_hash(self.password_hash, password)

    @property
    def profile_picture_path(self):
        if self.id is None:
            return None
        filename = PROFILE_PICTURES[(self.id - 1) % len(PROFILE_PICTURES)]
        return f"/static/profile_pictures/{filename}"

    def to_dict(self):
        return {"id": self.id, "username": self.username, "is_admin": self.is_admin,
                "profile_picture_path": self.profile_picture_path,
                "adopted_tree_id": self.adopted_tree_id,
                "adopted_at": self.adopted_at.isoformat() + "Z" if self.adopted_at else None}


class Tree(db.Model):
    __tablename__ = "trees"
    __table_args__ = (db.Index("ix_trees_lat_lon", "latitude", "longitude"),)

    id = db.Column(db.Integer, primary_key=True)
    tree_code = db.Column(db.String(100), unique=True, index=True)  # dataset treeID
    age = db.Column(db.Integer)
    introduction = db.Column(db.Text)
    neighborhood = db.Column(db.String(150))
    project_id = db.Column(db.String(100), index=True)
    type = db.Column(db.String(100), index=True)  # botanical name
    notes = db.Column(db.Text)
    owner_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="SET NULL"), index=True)

    latitude = db.Column(db.Float)
    longitude = db.Column(db.Float)
    altitude = db.Column(db.Float)
    local_x = db.Column(db.Float)
    local_y = db.Column(db.Float)
    local_z = db.Column(db.Float)
    height = db.Column(db.Float)
    dbh = db.Column(db.Float)  # trunk diameter at breast height
    crown_start_height = db.Column(db.Float)
    crown_diameter_max = db.Column(db.Float)
    crown_projection_area = db.Column(db.Float)
    total_volume = db.Column(db.Float)
    trunk_volume = db.Column(db.Float)
    crown_volume = db.Column(db.Float)

    # {"heights_m": [...15], "azimuths_deg": [...72], "radii_m": [[...72] x 15],
    #  "outline_m": [...72]} -- see importer.py for how it is built
    crown_profile = db.Column(db.JSON)
    model_path = db.Column(db.String(255))  # .glb file, relative to MODELS_DIR

    owner = db.relationship("User", back_populates="trees", foreign_keys=[owner_id])
    # Deleting a tree un-adopts it for everyone (their adopted_tree_id becomes NULL)
    adopters = db.relationship("User", back_populates="adopted_tree",
                               foreign_keys="User.adopted_tree_id")
    messages = db.relationship("Message", back_populates="tree", cascade="all, delete-orphan")
    memories = db.relationship("TreeMemory", back_populates="tree", cascade="all, delete-orphan")
    gifts = db.relationship("Gift", back_populates="tree", cascade="all, delete-orphan")
    notifications = db.relationship("Notification", back_populates="tree", cascade="all, delete-orphan")
    adopter_count = db.column_property(
        db.select(db.func.count(User.id)).where(User.adopted_tree_id == id)
        .correlate_except(User).scalar_subquery())

    def to_dict(self, include_profile=False):
        data = {
            "id": self.id,
            "tree_code": self.tree_code,
            "age": self.age,
            "introduction": self.introduction,
            "neighborhood": self.neighborhood,
            "project_id": self.project_id,
            "type": self.type,
            "notes": self.notes,
            "owner_id": self.owner_id,
            "has_model": self.model_path is not None,
            "adopter_count": self.adopter_count,
            "activity": self.activity,
            **{f: _finite(getattr(self, f)) for f in MEASUREMENT_FIELDS},
        }
        if include_profile:
            data["crown_profile"] = _finite(self.crown_profile)
        return data


class Message(db.Model):
    __tablename__ = "messages"
    __table_args__ = (db.CheckConstraint("length(content) BETWEEN 1 AND 280",
                                         name="ck_messages_content_length"),)

    id = db.Column(db.Integer, primary_key=True)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    author_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"),
                          nullable=False, index=True)
    # The fellow adopter the message hangs at the tree for: only the author
    # and this user can see it. NULL only on messages from the old public
    # wall, which nobody sees any more.
    recipient_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), index=True)
    content = db.Column(db.String(280), nullable=False)
    created_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())
    # Once the recipient has read it, a message is deleted (messages.py).

    tree = db.relationship("Tree", back_populates="messages")
    author = db.relationship("User", back_populates="messages", foreign_keys=[author_id])
    recipient = db.relationship("User", back_populates="received_messages",
                                foreign_keys=[recipient_id])

    notifications = db.relationship("Notification", back_populates="message", cascade="all, delete-orphan")

    def to_dict(self):
        return {"id": self.id, "tree_id": self.tree_id, "author_id": self.author_id,
                "author_profile_picture_path": self.author.profile_picture_path,
                "author_username": self.author.username, "content": self.content,
                "recipient_id": self.recipient_id,
                "recipient_username": self.recipient.username if self.recipient else None,
                "created_at": self.created_at.isoformat() + "Z"}


class TreeMemory(db.Model):
    """Something a user told a tree in the chat that the neighbours could act
    on, e.g. "job lost" or "passed exam". At most one per user: something new
    replaces it. Written by tree_memory.py."""

    __tablename__ = "tree_memories"
    __table_args__ = (db.Index("ix_tree_memories_tree_created", "tree_id", "created_at"),)

    id = db.Column(db.Integer, primary_key=True)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="CASCADE"), nullable=False)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, unique=True)
    summary = db.Column(db.String(60), nullable=False)  # a few words, e.g. "job lost"
    mood = db.Column(db.String(10), nullable=False)  # "positive" or "negative"
    created_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    tree = db.relationship("Tree", back_populates="memories")
    user = db.relationship("User", back_populates="tree_memories")
    responses = db.relationship("NudgeResponse", back_populates="memory",
                                cascade="all, delete-orphan")

    def to_dict(self):
        return {"id": self.id, "tree_id": self.tree_id, "user_id": self.user_id,
                "username": self.user.username, "summary": self.summary, "mood": self.mood,
                "created_at": self.created_at.isoformat() + "Z"}


class NudgeResponse(db.Model):
    """A neighbour reacted to the tree's suggestion to write to someone about
    their memory: "sent" (they left that person a message) or "dismissed"
    ("not now"). Either way the tree doesn't suggest it to them again."""

    __tablename__ = "nudge_responses"
    __table_args__ = (db.UniqueConstraint("memory_id", "user_id", name="uq_nudge_response"),)

    id = db.Column(db.Integer, primary_key=True)
    memory_id = db.Column(db.Integer, db.ForeignKey("tree_memories.id", ondelete="CASCADE"),
                          nullable=False)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    action = db.Column(db.String(10), nullable=False)  # "sent" or "dismissed"
    created_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    memory = db.relationship("TreeMemory", back_populates="responses")


class UserProfile(db.Model):
    """What a tree has learned about someone's interests from chatting with
    them: a few short phrases ("board games", "running"), never quotes or
    private details. One per person and tree; written by tree_profiles.py."""

    __tablename__ = "user_profiles"
    __table_args__ = (db.UniqueConstraint("tree_id", "user_id", name="uq_user_profile"),)

    id = db.Column(db.Integer, primary_key=True)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="CASCADE"), nullable=False)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    interests = db.Column(db.String(400), nullable=False, default="")  # "; "-separated
    updated_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    @property
    def interest_list(self):
        return [i for i in (self.interests or "").split("; ") if i]


class TreePost(db.Model):
    """Something the tree itself posts for its adopters: an activity several
    of them might enjoy together, matched from their profiles (tree_profiles.py).
    Shown as a green envelope; it stays for everyone, each reads it once."""

    __tablename__ = "tree_posts"

    id = db.Column(db.Integer, primary_key=True)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    activity = db.Column(db.String(80), nullable=False)  # e.g. "a board game evening"
    content = db.Column(db.String(400), nullable=False)
    created_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    reads = db.relationship("TreePostRead", cascade="all, delete-orphan", back_populates="post")

    def to_dict(self, viewer=None, reveal=True):
        return {"id": self.id, "tree_id": self.tree_id, "activity": self.activity,
                "content": self.content if reveal else None,
                **({} if reveal else {"locked": True}),
                "read": viewer is not None and any(r.user_id == viewer.id for r in self.reads),
                "created_at": self.created_at.isoformat() + "Z"}


class TreePostRead(db.Model):
    __tablename__ = "tree_post_reads"
    __table_args__ = (db.UniqueConstraint("post_id", "user_id", name="uq_tree_post_read"),)

    id = db.Column(db.Integer, primary_key=True)
    post_id = db.Column(db.Integer, db.ForeignKey("tree_posts.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    read_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    post = db.relationship("TreePost", back_populates="reads")


class Gift(db.Model):
    """Something given to a tree: a note (words), a care action or report
    (time), or a prepaid item from a partner shop hung on the tree (thing)."""
    __tablename__ = "gifts"

    id = db.Column(db.Integer, primary_key=True)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    author_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="SET NULL"), index=True)
    anonymous = db.Column(db.Boolean, nullable=False, default=False, server_default=db.false())
    tier = db.Column(db.String(10), nullable=False)  # words | time | thing
    note = db.Column(db.String(200), nullable=False, default="")
    created_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())
    # thing: the prepaid item and where it is picked up (shop ids come from the app's catalogue)
    item = db.Column(db.String(20))
    shop_id = db.Column(db.String(40), index=True)
    price_cents = db.Column(db.Integer)
    # time: either a care action (with an in-app photo) or a report
    care = db.Column(db.String(20))
    report = db.Column(db.String(20))
    has_photo = db.Column(db.Boolean, nullable=False, default=False, server_default=db.false())
    # words: each person reads a note once. After reading it, it is gone from
    # the tree for them (NoteRead), while everyone else still finds it until
    # they read it too. Pinned notes stay for everyone.
    pinned = db.Column(db.Boolean, nullable=False, default=False, server_default=db.false())

    tree = db.relationship("Tree", back_populates="gifts")
    author = db.relationship("User", back_populates="gifts")
    claim = db.relationship("Claim", back_populates="gift", uselist=False,
                            cascade="all, delete-orphan")
    reads = db.relationship("NoteRead", back_populates="gift", cascade="all, delete-orphan")
    notifications = db.relationship("NoteNotification", back_populates="gift",
                                    cascade="all, delete-orphan")

    def read_by(self, user):
        return user is not None and any(r.user_id == user.id for r in self.reads)

    def on_tree_for(self, user):
        """False for a note [user] already read (unless pinned): gone from the tree for them."""
        return self.tier != "words" or self.pinned or not self.read_by(user)

    def note_visible_to(self, user):
        """Notes are sealed until read. A hanging item's note: only its giver and
        whoever takes it read it. A words note: everyone once it is pinned;
        otherwise each person opens it with POST /gifts/<id>/read."""
        if self.tier == "thing":
            return user is not None and (self.author_id == user.id or (
                self.claim is not None and self.claim.user_id == user.id))
        if self.tier == "words":
            return self.pinned
        return True

    def to_dict(self, viewer=None, include_claim=True, reveal=False):
        visible_author = None if self.anonymous else self.author
        data = {
            "id": self.id, "tree_id": self.tree_id, "tier": self.tier,
            "author_username": visible_author.username if visible_author else None,
            "author_profile_picture_path": visible_author.profile_picture_path if visible_author else None,
            "anonymous": self.anonymous,
            "mine": viewer is not None and self.author_id == viewer.id,
            "note": self.note if reveal or self.note_visible_to(viewer) else None,
            "pinned": self.pinned,
            "read": self.tier == "words" and self.read_by(viewer),
            "item": self.item, "shop_id": self.shop_id, "price_cents": self.price_cents,
            "care": self.care, "report": self.report, "has_photo": self.has_photo,
            "created_at": self.created_at.isoformat() + "Z",
        }
        if include_claim:
            data["claim"] = self.claim.to_dict(viewer, include_gift=False) if self.claim else None
        return data


class NoteRead(db.Model):
    """Someone read a note (words gift): it is gone from the tree for them."""
    __tablename__ = "note_reads"
    __table_args__ = (db.UniqueConstraint("gift_id", "user_id", name="uq_note_read"),)

    id = db.Column(db.Integer, primary_key=True)
    gift_id = db.Column(db.Integer, db.ForeignKey("gifts.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    read_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    gift = db.relationship("Gift", back_populates="reads")
    user = db.relationship("User", back_populates="note_reads")


class Claim(db.Model):
    """Someone took a hanging thing gift: a short-lived code to show at the shop."""
    __tablename__ = "claims"

    id = db.Column(db.Integer, primary_key=True)
    gift_id = db.Column(db.Integer, db.ForeignKey("gifts.id", ondelete="CASCADE"),
                        nullable=False, unique=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="SET NULL"), index=True)
    code = db.Column(db.String(20), nullable=False, unique=True)  # RB-XXX-XXX
    created_at = db.Column(db.DateTime, nullable=False)
    expires_at = db.Column(db.DateTime, nullable=False)
    redeemed_at = db.Column(db.DateTime)

    gift = db.relationship("Gift", back_populates="claim")
    user = db.relationship("User", back_populates="claims")

    def to_dict(self, viewer=None, include_gift=True):
        # The code is only shown to whoever took the gift; others see the state.
        mine = viewer is not None and self.user_id == viewer.id
        data = {
            "code": self.code if mine else None, "mine": mine,
            "created_at": self.created_at.isoformat() + "Z",
            "expires_at": self.expires_at.isoformat() + "Z",
            "redeemed_at": self.redeemed_at.isoformat() + "Z" if self.redeemed_at else None,
        }
        if include_gift:
            data["gift"] = self.gift.to_dict(viewer, include_claim=False)
        return data


class NoteNotification(db.Model):
    __tablename__ = "note_notifications"
    __table_args__ = (db.UniqueConstraint("user_id", "gift_id", name="uq_note_notification"),)

    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    gift_id = db.Column(db.Integer, db.ForeignKey("gifts.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    is_read = db.Column(db.Boolean, nullable=False, default=False, server_default=db.false())

    gift = db.relationship("Gift", back_populates="notifications")

    def to_dict(self):
        return {
            "id": self.id, "type": "new_note", "tree_id": self.gift.tree_id,
            "gift_id": self.gift_id, "is_read": self.is_read,
            "title": "Kind words are hanging at your tree",
            "body": "Someone left a note for your tree community.",
            "created_at": self.gift.created_at.isoformat() + "Z",
        }


class Notification(db.Model):
    __tablename__ = "notifications"
    __table_args__ = (
        db.CheckConstraint("(type = 'new_message' AND message_id IS NOT NULL) OR "
                           "(type = 'new_adopter' AND message_id IS NULL)", name="ck_notification_event"),
        db.UniqueConstraint("user_id", "message_id", name="uq_notification_recipient_message"),
        db.Index("ix_notifications_recipient_read_created", "user_id", "is_read", "created_at", "id"),
        db.Index("ix_notifications_recipient_created", "user_id", "created_at", "id"),
    )
    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    actor_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    tree_id = db.Column(db.Integer, db.ForeignKey("trees.id", ondelete="CASCADE"), nullable=False)
    message_id = db.Column(db.Integer, db.ForeignKey("messages.id", ondelete="CASCADE"))
    type = db.Column(db.String(20), nullable=False)
    is_read = db.Column(db.Boolean, nullable=False, default=False, server_default=db.false())
    created_at = db.Column(db.DateTime, nullable=False, server_default=db.func.now())

    recipient = db.relationship("User", foreign_keys=[user_id], back_populates="notifications")
    actor = db.relationship("User", foreign_keys=[actor_id], back_populates="acted_notifications")
    tree = db.relationship("Tree", back_populates="notifications")
    message = db.relationship("Message", back_populates="notifications")

    def to_dict(self):
        username = self.actor.username
        if self.type == "new_message":
            title = "A message is waiting at your tree"
            body = f"{username} left a message for you at your tree."
        else:
            title = "Your tree community is growing"
            body = f"{username} joined your tree community."
        return {"id": self.id, "type": self.type, "user_id": self.user_id,
                "actor_id": self.actor_id, "actor_username": username, "tree_id": self.tree_id,
                "tree_code": self.tree.tree_code, "message_id": self.message_id,
                "title": title, "body": body, "is_read": self.is_read,
                "created_at": self.created_at.isoformat() + "Z"}


def upgrade_schema():
    """Add columns that `db.create_all()` does not add to existing tables."""
    added = {
        "messages": {"recipient_id": "INTEGER REFERENCES users(id) ON DELETE CASCADE"},
        "gifts": {"pinned": "BOOLEAN NOT NULL DEFAULT 0"},
    }
    inspector = db.inspect(db.engine)
    with db.engine.begin() as connection:
        for table, new_columns in added.items():
            columns = {c["name"] for c in inspector.get_columns(table)}
            for name, sql_type in new_columns.items():
                if name not in columns:
                    connection.execute(db.text(f"ALTER TABLE {table} ADD COLUMN {name} {sql_type}"))
        connection.execute(db.text(
            "CREATE INDEX IF NOT EXISTS ix_messages_recipient_id ON messages (recipient_id)"))


def _finite(value):
    """Replace NaN/±inf (also nested in lists/dicts) with None; they are not valid JSON."""
    if isinstance(value, float):
        return value if math.isfinite(value) else None
    if isinstance(value, list):
        return [_finite(v) for v in value]
    if isinstance(value, dict):
        return {k: _finite(v) for k, v in value.items()}
    return value


# How much has happened at a tree: everything ever hung there (gifts, notes,
# care actions, also taken ones) and the messages its adopters left. The map
# shows trees differently by it. Defined here, after Gift and Message.
Tree.activity = db.column_property(
    db.select(db.func.count(Gift.id)).where(Gift.tree_id == Tree.id)
    .correlate_except(Gift).scalar_subquery()
    + db.select(db.func.count(Message.id)).where(Message.tree_id == Tree.id)
    .correlate_except(Message).scalar_subquery())


def haversine_m(lat1, lon1, lat2, lon2):
    """Great-circle distance between two points in metres."""
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(min(a, 1.0)))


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


def create_tree(data, owner=None):
    """Create a tree from a dict with `type` and any of MEASUREMENT_FIELDS,
    `notes`, `tree_code`, `project_id` and `crown_profile`."""
    tree = Tree(
        type=data.get("type"),
        tree_code=data.get("tree_code"),
        project_id=data.get("project_id"),
        notes=data.get("notes"),
        crown_profile=data.get("crown_profile"),
        owner=owner,
        **{f: data.get(f) for f in MEASUREMENT_FIELDS},
    )
    db.session.add(tree)
    db.session.commit()
    return tree
