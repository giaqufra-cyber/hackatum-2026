"""Authenticated messages attached to trees."""

from flask import Blueprint, abort, request
from sqlalchemy.orm import joinedload

from auth import current_user
from db import Message, Notification, Tree, User, db

bp = Blueprint("messages", __name__)


@bp.post("/trees/<int:tree_id>/messages")
def create_message(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    data = request.get_json(silent=True)
    content = data.get("content") if isinstance(data, dict) else None
    if not isinstance(content, str) or not 1 <= len(content.strip()) <= 280:
        abort(400, "Content must contain between 1 and 280 characters")
    author = current_user()
    if author.adopted_tree_id != tree.id:
        abort(403, "Only people who adopted this tree can leave a message")
    message = Message(tree=tree, author=author, content=content.strip())
    db.session.add(message)
    db.session.flush()
    recipients = User.query.filter(User.adopted_tree_id == tree.id, User.id != message.author_id).all()
    db.session.add_all([Notification(user_id=user.id, actor_id=message.author_id,
                                     tree_id=tree.id, message_id=message.id, type="new_message")
                        for user in recipients])
    db.session.commit()
    return message.to_dict(), 201


@bp.get("/trees/<int:tree_id>/messages")
def list_messages(tree_id):
    db.session.get(Tree, tree_id) or abort(404)
    query = Message.query.options(joinedload(Message.author)).filter_by(tree_id=tree_id)
    # ?after_id=<id>: only messages newer than the newest one the client has
    # (cheap polling for "are there new messages on this wall?").
    raw_after = request.args.get("after_id")
    if raw_after is not None:
        try:
            after_id = int(raw_after)
        except ValueError:
            abort(400, "after_id must be an integer")
        query = query.filter(Message.id > after_id)
    messages = query.order_by(Message.created_at.desc(), Message.id.desc()).all()
    return [message.to_dict() for message in messages]


@bp.delete("/messages/<int:message_id>")
def delete_message(message_id):
    message = db.session.get(Message, message_id) or abort(404)
    user = current_user()
    if message.author_id != user.id and not user.is_admin:
        abort(403, "You can only delete your own messages")
    db.session.delete(message)
    db.session.commit()
    return "", 204
