"""What a tree remembers from its chats: things the neighbours could act on.

After each chat reply, a small Claude call classifies the user's latest message
(with a little context). Only strong emotions and notable life events, good or
bad, are kept, as a few words ("job lost", "passed exam") with a mood and a
timestamp. Small talk is not stored, and nothing is stored verbatim. Each user
has at most one memory: something new replaces the old one.

The classification runs in a background thread, so the chat doesn't wait for
it. Memories older than RETENTION_DAYS are deleted.
"""

import json
import logging
import threading
from datetime import datetime, timedelta, timezone

import anthropic
from flask import Blueprint, abort, current_app

import tree_chat
from auth import current_user
from db import TreeMemory, Tree, User, db

bp = Blueprint("tree_memory", __name__)
log = logging.getLogger(__name__)

MODEL = tree_chat.MODEL  # the same model the tree chats with
RETENTION_DAYS = tree_chat.MEMORY_DAYS  # the chat uses memories just as long
RECENT_DAYS = 14  # what GET /trees/<id>/memories returns
CONTEXT_MESSAGES = 4  # the user's message plus a few before it

CLASSIFIER_PROMPT = """You help a neighbourhood app notice when people could use a kind word or would enjoy being congratulated. People chat with a street tree; you see the latest thing one person said (with a little context) and decide whether it is worth remembering for the neighbours who also look after this tree.

Save it only if the person shares a strong emotion or a notable event in their own life that a neighbour could react to, for example: a bad day, losing a job, a breakup, feeling lonely, grief, stress before an exam, or happy news like a new job, a passed exam, a birthday, a new baby, moving in. Do not save small talk, questions about the tree, jokes, mild moods, opinions, or things about other people.

If you save it, describe what happened in 2 to 4 plain lowercase words, like "job lost", "bad day at work", "passed driving test", "feeling lonely". Keep only the gist: no names, places, numbers, health details or quotes. If the person mentions self-harm, suicide or being in danger, save it only as "very hard time" with mood "negative".

What is already remembered about this person is listed too; if the message is about the same thing, do not save it again. Something new and at least as important replaces it."""

SCHEMA = {
    "type": "object",
    "properties": {
        "save": {"type": "boolean"},
        "summary": {"type": "string", "description": "2 to 4 lowercase words; empty if save is false"},
        "mood": {"type": "string", "enum": ["positive", "negative"]},
    },
    "required": ["save", "summary", "mood"],
    "additionalProperties": False,
}


def remember_later(tree_id, user_id, messages):
    """Classifies and stores the chat's latest user message in the background.
    `messages` is the API message list sent to the chat (oldest first)."""
    app = current_app._get_current_object()
    args = (app, tree_id, user_id, messages[-CONTEXT_MESSAGES:])
    if app.config.get("TREE_MEMORY_SYNC"):  # tests: run right away
        _remember(*args)
    else:
        threading.Thread(target=_remember, args=args, daemon=True).start()


def _remember(app, tree_id, user_id, messages):
    with app.app_context():
        try:
            current = TreeMemory.query.filter_by(user_id=user_id).first()
            result = classify(messages, [current.summary] if current else [])
            if result:
                if current:  # one memory per user: the new one replaces it
                    db.session.delete(current)
                    db.session.flush()
                db.session.add(TreeMemory(tree_id=tree_id, user_id=user_id, **result))
            _prune(tree_id)
            db.session.commit()
        except Exception:  # never let memory break the chat
            db.session.rollback()
            log.exception("Tree memory: could not classify or save")


def classify(messages, known=()):
    """{"summary", "mood"} if the latest user message is worth remembering, else None."""
    lines = [f"{'Person' if m['role'] == 'user' else 'Tree'}: {m['content']}" for m in messages]
    prompt = ("Conversation (the last line is the message to judge):\n" + "\n".join(lines)
              + "\n\nAlready remembered about this person: "
              + (", ".join(f'"{k}"' for k in known) if known else "nothing"))
    response = tree_chat.client().messages.create(
        model=MODEL,
        max_tokens=16000,
        system=CLASSIFIER_PROMPT,
        messages=[{"role": "user", "content": prompt}],
        output_config={"effort": "low", "format": {"type": "json_schema", "schema": SCHEMA}},
    )
    if response.stop_reason != "end_turn":  # refusal, or cut off
        return None
    text = next((b.text for b in response.content if b.type == "text"), "")
    data = json.loads(text)
    summary = " ".join(data["summary"].split()).lower()[:60]
    if not data["save"] or not summary:
        return None
    return {"summary": summary, "mood": data["mood"]}


def _prune(tree_id):
    cutoff = datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(days=RETENTION_DAYS)
    TreeMemory.query.filter(TreeMemory.tree_id == tree_id,
                            TreeMemory.created_at < cutoff).delete()


@bp.get("/trees/<int:tree_id>/memories")
def list_memories(tree_id):
    """What the tree remembers from the last RECENT_DAYS, newest first. Only
    for people who adopted this tree (its community) and admins."""
    db.session.get(Tree, tree_id) or abort(404)
    user = current_user()
    if user.adopted_tree_id != tree_id and not user.is_admin:
        abort(403, "Only the tree's community can see what it remembers")
    since = datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(days=RECENT_DAYS)
    memories = (TreeMemory.query.join(User)
                .filter(TreeMemory.tree_id == tree_id, TreeMemory.created_at >= since)
                .order_by(TreeMemory.created_at.desc(), TreeMemory.id.desc()).limit(50))
    return [m.to_dict() for m in memories]
