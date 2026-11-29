"""Recipient-scoped notification polling endpoints."""

import math

from flask import Blueprint, abort, request
from sqlalchemy.orm import joinedload

from auth import current_user
from db import Gift, Message, NoteNotification, Notification, db, haversine_m
from presence import REACH_M

bp = Blueprint("notifications", __name__)
NEARBY_RADIUS_M = REACH_M
DELIVERY_BATCH_SIZE = 20


def recipient_query():
    return Notification.query.filter_by(user_id=current_user().id)


def note_query(tree_id):
    return NoteNotification.query.filter_by(user_id=current_user().id, is_read=False).filter(
        NoteNotification.gift.has(tree_id=tree_id))


def coordinates(payload):
    if not isinstance(payload, dict):
        abort(400, "JSON with lat and lon is required")
    lat, lon = payload.get("lat"), payload.get("lon")
    for value, bound in ((lat, 90), (lon, 180)):
        if type(value) not in (int, float) or not -bound <= value <= bound:
            abort(400, "lat and lon must be valid coordinates")
    return lat, lon


@bp.post("/notifications/nearby")
def nearby_notifications():
    data = request.get_json(silent=True)
    lat, lon = coordinates(data)
    tree_id = data.get("tree_id")
    if type(tree_id) is not int or tree_id <= 0:
        abort(400, "tree_id must be a positive integer")
    user = current_user()
    tree = user.adopted_tree
    if (tree is None or tree.id != tree_id or tree.latitude is None or tree.longitude is None
            or not math.isfinite(tree.latitude) or not math.isfinite(tree.longitude)
            or haversine_m(lat, lon, tree.latitude, tree.longitude) > NEARBY_RADIUS_M):
        return []

    rows = (recipient_query().filter_by(tree_id=tree.id, is_read=False)
            .options(joinedload(Notification.actor), joinedload(Notification.tree))
            .order_by(Notification.created_at, Notification.id).limit(DELIVERY_BATCH_SIZE).all())
    notes = (note_query(tree.id).join(NoteNotification.gift)
             .options(joinedload(NoteNotification.gift))
             .order_by(Gift.created_at, NoteNotification.id).limit(DELIVERY_BATCH_SIZE).all())
    alerts = [row.to_dict() for row in rows] + [note.to_dict() for note in notes]
    alerts.sort(key=lambda row: row["created_at"])
    return alerts[:DELIVERY_BATCH_SIZE]


@bp.post("/notifications/nearby/seen")
def mark_nearby_seen():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        abort(400, "JSON body required")
    ids, note_ids = data.get("ids", []), data.get("note_ids", [])
    if (not isinstance(ids, list) or not isinstance(note_ids, list)
            or not 1 <= len(ids) + len(note_ids) <= DELIVERY_BATCH_SIZE
            or any(type(value) is not int or not 0 < value <= 2**63 - 1
                   for value in [*ids, *note_ids])):
        abort(400, "ids and note_ids must contain 1 to 20 notification IDs in total")

    user = current_user()
    if ids:
        (recipient_query().filter_by(tree_id=user.adopted_tree_id, is_read=False)
         .filter(Notification.id.in_(ids)).update({Notification.is_read: True}))
    if note_ids:
        note_query(user.adopted_tree_id).filter(NoteNotification.id.in_(note_ids)).update(
            {NoteNotification.is_read: True}, synchronize_session=False)
    db.session.commit()
    return "", 204


@bp.get("/notifications")
def list_notifications():
    raw_limit = request.args.get("limit", "50")
    try:
        limit = int(raw_limit)
    except ValueError:
        abort(400, "limit must be an integer between 1 and 100")
    if not 1 <= limit <= 100:
        abort(400, "limit must be an integer between 1 and 100")
    unread = request.args.get("unread", "false").lower()
    if unread not in ("true", "false"):
        abort(400, "unread must be true or false")
    query = recipient_query().options(joinedload(Notification.actor), joinedload(Notification.tree))
    if unread == "true":
        query = query.filter_by(is_read=False)
    rows = query.order_by(Notification.created_at.desc(), Notification.id.desc()).limit(limit).all()
    return [row.to_dict() for row in rows]


def filtered(query):
    """Optional ?tree_id=…&type=new_message|new_adopter filters."""
    tree_id = request.args.get("tree_id")
    if tree_id is not None:
        if not tree_id.isdigit():
            abort(400, "tree_id must be a tree id")
        query = query.filter_by(tree_id=int(tree_id))
    kind = request.args.get("type")
    if kind is not None:
        if kind not in ("new_message", "new_adopter"):
            abort(400, "type must be new_message or new_adopter")
        query = query.filter_by(type=kind)
    return query


@bp.get("/notifications/unread-count")
def unread_count():
    result = {"unread_count": filtered(recipient_query()).filter_by(is_read=False).count()}
    tree_id = request.args.get("tree_id", type=int)
    if tree_id is not None and request.args.get("type") == "new_message":
        result["unread_personal_count"] = Message.query.filter_by(
            tree_id=tree_id, recipient_id=current_user().id).count()
    return result


@bp.patch("/notifications/<int:notification_id>/read")
def mark_read(notification_id):
    notification = (recipient_query().options(joinedload(Notification.actor), joinedload(Notification.tree))
                    .filter_by(id=notification_id).first()) or abort(404)
    notification.is_read = True
    db.session.commit()
    return notification.to_dict()


@bp.post("/notifications/read-all")
def read_all():
    count = filtered(recipient_query()).filter_by(is_read=False).update({Notification.is_read: True})
    db.session.commit()
    return {"updated_count": count}
