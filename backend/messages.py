"""Messages that hang at a tree for one of its adopters.

An adopter leaves a message at their tree for a fellow adopter. Only the two
of them can see it. Once the recipient has read it, it is deleted. Leaving
and reading one both need you at the tree (presence.py): away from it, the
messages waiting for you show without their text.
"""

from flask import Blueprint, abort, request
from sqlalchemy import or_
from sqlalchemy.orm import joinedload

from auth import current_user
from db import Message, Notification, Tree, User, db
from presence import near, require_near
from tree_memory import answer_nudges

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
    require_near(tree, "leave a message")
    recipient_id = data.get("recipient_id")
    if not isinstance(recipient_id, int) or isinstance(recipient_id, bool):
        abort(400, "recipient_id must be the user id of someone who adopted this tree")
    if recipient_id == author.id:
        abort(400, "You cannot leave a message for yourself")
    recipient = db.session.get(User, recipient_id)
    if recipient is None or recipient.adopted_tree_id != tree.id:
        abort(400, "Messages can only go to people who adopted this tree")
    message = Message(tree=tree, author=author, recipient=recipient, content=content.strip())
    db.session.add(message)
    db.session.flush()
    db.session.add(Notification(user_id=recipient.id, actor_id=author.id, tree_id=tree.id,
                                message_id=message.id, type="new_message"))
    answer_nudges(author, recipient, tree.id)  # the tree stops suggesting it
    db.session.commit()
    return message.to_dict(), 201


@bp.get("/trees/<int:tree_id>/messages")
def list_messages(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    user = current_user()
    # Only adopters read the messages at a tree
    if user.adopted_tree_id != tree_id:
        return []
    # Only the messages you left or that wait for you
    query = (Message.query.options(joinedload(Message.author), joinedload(Message.recipient))
             .filter(Message.tree_id == tree_id, Message.recipient_id.is_not(None))
             .filter(or_(Message.author_id == user.id, Message.recipient_id == user.id)))
    # ?after_id=<id>: only messages newer than the newest one the client has
    # (cheap polling for "are there new messages at this tree?").
    raw_after = request.args.get("after_id")
    if raw_after is not None:
        try:
            after_id = int(raw_after)
        except ValueError:
            abort(400, "after_id must be an integer")
        query = query.filter(Message.id > after_id)
    messages = query.order_by(Message.created_at.desc(), Message.id.desc()).all()
    # Away from the tree you see that something waits for you, not what
    here = near(tree)
    rows = []
    for message in messages:
        row = message.to_dict()
        if not here and message.recipient_id == user.id:
            row.update(content=None, locked=True)
        rows.append(row)
    return rows


@bp.post("/messages/<int:message_id>/read")
def read_message(message_id):
    """The recipient has read the message: it is deleted."""
    message = db.session.get(Message, message_id) or abort(404)
    user = current_user()
    if message.recipient_id != user.id:
        abort(403, "Only the person the message is for can read it")
    if user.adopted_tree_id != message.tree_id:
        abort(403, "Only people who adopted this tree can read its messages")
    require_near(message.tree, "read your message")
    db.session.delete(message)
    db.session.commit()
    return "", 204


@bp.delete("/messages/<int:message_id>")
def delete_message(message_id):
    message = db.session.get(Message, message_id) or abort(404)
    user = current_user()
    if message.author_id != user.id and not user.is_admin:
        abort(403, "You can only delete your own messages")
    db.session.delete(message)
    db.session.commit()
    return "", 204
