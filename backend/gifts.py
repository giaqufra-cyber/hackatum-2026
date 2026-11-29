"""Gifts on trees, taking hanging gifts and redeeming them at partner shops.

Flow for a "thing" gift: someone prepays an item at a partner shop and hangs it
on a tree (`POST /trees/<id>/gifts`). Someone else under the tree takes it
(`POST /gifts/<id>/claim`) and gets a code valid for 30 minutes, which the shop
marks as redeemed (`POST /claims/redeem`). A code that runs out unredeemed is
released: the gift hangs on the tree again and the taker's weekly limit is
free again. Payment and shop login are mocked.
"""

import secrets
from datetime import datetime, timedelta, timezone

from flask import Blueprint, abort, request
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import joinedload

from auth import current_user
from db import Claim, Gift, Message, NoteNotification, NoteRead, Tree, User, db
from presence import require_near

bp = Blueprint("gifts", __name__)

TIERS = ("words", "time", "thing")
ITEM_PRICES_CENTS = {"brezn": 150, "coffee": 280, "water": 150, "beer": 350}
CARE_ACTIONS = ("water", "cleanPit")
REPORT_TYPES = ("fullBin", "noise", "crowding", "damage")
NOTE_MAX = 200
CLAIM_VALIDITY = timedelta(minutes=30)
CLAIM_COOLDOWN = timedelta(days=7)
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O, 1/I


def _now():
    return datetime.now(timezone.utc).replace(tzinfo=None)  # naive UTC, as SQLite stores it


def normalize_code(code):
    """'rb abc-def', 'ABCDEF' and 'RB-ABC-DEF' all become 'RB-ABC-DEF'."""
    raw = "".join(c for c in str(code).upper() if c.isalnum())
    if raw.startswith("RB") and len(raw) == 8:
        raw = raw[2:]
    return f"RB-{raw[:3]}-{raw[3:]}" if len(raw) == 6 else None


def _new_code():
    while True:
        s = "".join(secrets.choice(CODE_ALPHABET) for _ in range(6))
        code = f"RB-{s[:3]}-{s[3:]}"
        if not Claim.query.filter_by(code=code).first():
            return code


def release_lapsed_claims():
    """Codes that ran out without being redeemed: the gift hangs again and the
    claim no longer counts towards its taker's weekly limit."""
    lapsed = Claim.query.filter(Claim.redeemed_at.is_(None), Claim.expires_at < _now()).all()
    for claim in lapsed:
        db.session.delete(claim)
    if lapsed:
        db.session.commit()


@bp.before_request
def _release_before_reading():
    # The shop still gets "expired" for a code that just ran out
    if request.endpoint != "gifts.redeem":
        release_lapsed_claims()


def _require_adopter(user, tree_id, action):
    """Only people who adopted the tree may take its gifts or read its notes."""
    if user.adopted_tree_id != tree_id:
        abort(403, f"Only people who adopted this tree can {action}")


def _gift_query():
    return Gift.query.options(joinedload(Gift.author), joinedload(Gift.claim),
                              joinedload(Gift.reads))


@bp.post("/trees/<int:tree_id>/gifts")
def create_gift(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        abort(400, "JSON body required")
    tier = data.get("tier")
    if tier not in TIERS:
        abort(400, f"tier must be one of: {', '.join(TIERS)}")
    note = data.get("note") or ""
    if not isinstance(note, str) or len(note.strip()) > NOTE_MAX:
        abort(400, f"note must be text of at most {NOTE_MAX} characters")
    note = note.strip()
    if tier in ("words", "thing") and not note:
        abort(400, "A note is required for this gift")
    require_near(tree, "hang something on it")

    fields = {}
    if tier == "thing":
        item, shop_id = data.get("item"), data.get("shop_id")
        if item not in ITEM_PRICES_CENTS:
            abort(400, f"item must be one of: {', '.join(ITEM_PRICES_CENTS)}")
        if not isinstance(shop_id, str) or not shop_id.strip():
            abort(400, "shop_id is required for a thing gift")
        fields = {"item": item, "shop_id": shop_id.strip(), "price_cents": ITEM_PRICES_CENTS[item]}
    elif tier == "time":
        care, report = data.get("care"), data.get("report")
        if (care is None) == (report is None):
            abort(400, "A time gift needs either 'care' or 'report'")
        if care is not None:
            if care not in CARE_ACTIONS:
                abort(400, f"care must be one of: {', '.join(CARE_ACTIONS)}")
            if not data.get("has_photo"):
                abort(400, "A care action needs a photo")
            fields = {"care": care, "has_photo": True}
        else:
            if report not in REPORT_TYPES:
                abort(400, f"report must be one of: {', '.join(REPORT_TYPES)}")
            fields = {"report": report}

    # A pinned note stays on the tree after it was read
    pinned = data.get("pinned", False)
    if not isinstance(pinned, bool):
        abort(400, "pinned must be true or false")
    if pinned and tier != "words":
        abort(400, "Only notes (words gifts) can be pinned")

    gift = Gift(tree=tree, author=current_user(), tier=tier, note=note, pinned=pinned,
                anonymous=bool(data.get("anonymous")), **fields)
    db.session.add(gift)
    if tier == "words":
        recipients = db.session.scalars(
            db.select(User.id).where(User.adopted_tree_id == tree.id,
                                     User.id != current_user().id)
        )
        db.session.add_all(NoteNotification(user_id=user_id, gift=gift) for user_id in recipients)
    db.session.commit()
    return gift.to_dict(current_user()), 201


@bp.get("/trees/<int:tree_id>/gifts")
def list_gifts(tree_id):
    db.session.get(Tree, tree_id) or abort(404)
    gifts = (_gift_query().filter_by(tree_id=tree_id)
             .order_by(Gift.created_at.desc(), Gift.id.desc()).all())
    viewer = current_user()
    # Notes you already read (unless pinned) are gone from the tree for you
    return [g.to_dict(viewer) for g in gifts if g.on_tree_for(viewer)]


def _note_or_404(gift_id):
    gift = db.session.get(Gift, gift_id) or abort(404)
    if gift.tier != "words":
        abort(404, "No such note")
    return gift


@bp.post("/gifts/<int:gift_id>/read")
def read_note(gift_id):
    """Opens a note and returns it with its text. Afterwards it is gone from
    the tree for you (also for its author), unless it is pinned; everyone
    else still finds it until they read it themselves."""
    gift = _note_or_404(gift_id)
    user = current_user()
    _require_adopter(user, gift.tree_id, "read its notes")
    require_near(gift.tree, "read its notes")
    if not gift.on_tree_for(user):
        abort(404, "You already read this note")
    if not gift.read_by(user):
        db.session.add(NoteRead(gift=gift, user=user, read_at=_now()))
        NoteNotification.query.filter_by(user_id=user.id, gift_id=gift.id).update(
            {NoteNotification.is_read: True})
        db.session.commit()
    return gift.to_dict(user, reveal=True)


@bp.put("/gifts/<int:gift_id>/pin")
def pin_note(gift_id):
    """The author pins (`{"pinned": true}`) or unpins their note. Unpinned,
    it is gone for everyone who already read it."""
    gift = _note_or_404(gift_id)
    user = current_user()
    if gift.author_id != user.id and not user.is_admin:
        abort(403, "Only the author can pin a note")
    data = request.get_json(silent=True)
    pinned = data.get("pinned") if isinstance(data, dict) else None
    if not isinstance(pinned, bool):
        abort(400, "JSON body with 'pinned': true or false is required")
    gift.pinned = pinned
    db.session.commit()
    return gift.to_dict(user)


@bp.get("/me/gifts")
def my_gifts():
    gifts = (_gift_query().filter_by(author_id=current_user().id)
             .order_by(Gift.created_at.desc(), Gift.id.desc()).all())
    return [g.to_dict(current_user()) for g in gifts]


@bp.get("/me/stats")
def my_stats():
    """Counts for the profile card: gifts you gave (all tiers, anonymous ones
    included), the care actions among them and your wall posts."""
    user_id = current_user().id
    gifts = Gift.query.filter_by(author_id=user_id)
    return {
        "gifts_given": gifts.count(),
        "care_actions": gifts.filter(Gift.care.isnot(None)).count(),
        "wall_posts": Message.query.filter_by(author_id=user_id).count(),
    }


@bp.post("/gifts/<int:gift_id>/claim")
def claim_gift(gift_id):
    gift = db.session.get(Gift, gift_id) or abort(404)
    user = current_user()
    if gift.tier != "thing":
        abort(400, "Only hanging things can be taken")
    _require_adopter(user, gift.tree_id, "take its gifts")
    require_near(gift.tree, "take its gifts")
    if gift.claim is not None:
        abort(409, "This gift was already taken")
    now = _now()
    last = (Claim.query.filter_by(user_id=user.id)
            .order_by(Claim.created_at.desc()).first())
    if last is not None and last.created_at > now - CLAIM_COOLDOWN:
        abort(429, "Only one hanging gift per week")
    claim = Claim(gift=gift, user=user, code=_new_code(),
                  created_at=now, expires_at=now + CLAIM_VALIDITY)
    db.session.add(claim)
    try:
        db.session.commit()
    except IntegrityError:  # someone took it at the same moment
        db.session.rollback()
        abort(409, "This gift was already taken")
    return claim.to_dict(user), 201


@bp.get("/me/claims")
def my_claims():
    claims = (Claim.query.options(joinedload(Claim.gift))
              .filter_by(user_id=current_user().id)
              .order_by(Claim.created_at.desc()).all())
    return [c.to_dict(current_user()) for c in claims]


@bp.post("/me/claims/reset")
def reset_weekly_limit():
    """Demo helper: lets you take another gift by moving your recent claims
    back past the weekly cooldown (codes and redemptions stay as they are)."""
    cutoff = _now() - CLAIM_COOLDOWN
    recent = Claim.query.filter(Claim.user_id == current_user().id,
                                Claim.created_at > cutoff).all()
    for claim in recent:
        claim.created_at -= CLAIM_COOLDOWN
    db.session.commit()
    return "", 204


@bp.post("/claims/redeem")
def redeem():
    """Shop side: hand out the item for a code. Business outcomes are answered
    with 200 and a `status`, so the shop screen can show them."""
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or not data.get("code") or not data.get("shop_id"):
        abort(400, "'code' and 'shop_id' are required")
    code = normalize_code(data["code"])
    claim = code and Claim.query.filter_by(code=code).first()
    if not claim:
        return {"status": "unknown", "claim": None}
    if claim.gift.shop_id != data["shop_id"]:
        status = "wrong_shop"
    elif claim.redeemed_at is not None:
        status = "already_redeemed"
    elif _now() > claim.expires_at:
        status = "expired"
    else:
        claim.redeemed_at = _now()
        db.session.commit()
        status = "ok"
    result = claim.to_dict(current_user())
    result["code"] = claim.code  # the shop typed it in
    return {"status": status, "claim": result}


@bp.get("/shops/<shop_id>/gifts")
def shop_gifts(shop_id):
    """Thing gifts hung at a shop in the last `days` days (default 7), newest first."""
    days = request.args.get("days", 7, type=int)
    if not 1 <= days <= 365:
        abort(400, "days must be between 1 and 365")
    gifts = (_gift_query().filter(Gift.shop_id == shop_id, Gift.tier == "thing",
                                  Gift.created_at >= _now() - timedelta(days=days))
             .order_by(Gift.created_at.desc(), Gift.id.desc()).all())
    viewer = current_user()
    return [g.to_dict(viewer) for g in gifts]
