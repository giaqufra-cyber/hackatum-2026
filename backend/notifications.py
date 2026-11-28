"""Recipient-scoped notification polling endpoints."""

from flask import Blueprint, abort, request
from sqlalchemy.orm import joinedload

from auth import current_user
from db import Notification, db

bp = Blueprint("notifications", __name__)


def recipient_query():
    return Notification.query.filter_by(user_id=current_user().id)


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


@bp.get("/notifications/unread-count")
def unread_count():
    return {"unread_count": recipient_query().filter_by(is_read=False).count()}


@bp.patch("/notifications/<int:notification_id>/read")
def mark_read(notification_id):
    notification = (recipient_query().options(joinedload(Notification.actor), joinedload(Notification.tree))
                    .filter_by(id=notification_id).first()) or abort(404)
    notification.is_read = True
    db.session.commit()
    return notification.to_dict()


@bp.post("/notifications/read-all")
def read_all():
    count = recipient_query().filter_by(is_read=False).update({Notification.is_read: True})
    db.session.commit()
    return {"updated_count": count}
