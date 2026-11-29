"""What a tree learns about the people who talk to it, and the activities it
suggests to them.

Profiles: after each chat reply, a small Claude call (in the background, like
tree_memory.py) updates what the tree knows about the person's interests: a
few short, general phrases ("board games", "running along the Isar",
"baking"), never quotes, names, health or other private details. One profile
per person and tree (UserProfile).

Suggestions: when the tree knows the interests of at least MIN_PEOPLE of its
adopters and has learned something new since its last suggestion, another
Claude call looks for one activity several of them might enjoy together and
writes it as a short post from the tree, like "I think some of you might
enjoy a board game evening. Maybe you could meet up on Friday?" (TreePost).
It never says who likes what. To keep it rare, a tree posts at most once
every SUGGEST_EVERY_DAYS. Posts show as green envelopes on the trunk and the
message wall; adopters read them at the tree (presence.py), each once.

`flask suggest-activities` checks every tree now (for the demo; `--force`
ignores the waiting time).
"""

import json
import logging
import threading
from datetime import datetime, timedelta, timezone

from flask import Blueprint, abort, current_app

import tree_chat
from auth import current_user
from db import Tree, TreePost, TreePostRead, User, UserProfile, db
from presence import near, require_near

bp = Blueprint("tree_profiles", __name__)
log = logging.getLogger(__name__)

MODEL = tree_chat.MODEL
CONTEXT_MESSAGES = 6  # the user's message plus a few before it
MAX_INTERESTS = 8
MIN_PEOPLE = 2  # profiles needed before the tree suggests anything
SUGGEST_EVERY_DAYS = 10  # at most one suggestion per tree in this time
SHOW_DAYS = 21  # how long a post stays on the tree

PROFILE_PROMPT = """People chat with a street tree in a neighbourhood app. You keep a short list of what one person enjoys, so the tree can later suggest activities that several of its neighbours would like to do together.

You see the latest messages and what is already known. Return the updated list of interests: hobbies, sports, food, music, things they like doing outdoors or with others, and when they are usually free if they say so (like "free on weekends"). Each one 1 to 4 plain lowercase words, like "board games", "running", "jazz concerts", "baking bread", "free on weekend mornings".

Keep only general interests. Never store names, addresses, jobs, health, religion, politics, relationships, money, or anything private or sensitive, and nothing about other people. Keep what is still true from before, drop what the person says they no longer like, keep at most 8, most telling first. Set changed to false if nothing new was learned."""

PROFILE_SCHEMA = {
    "type": "object",
    "properties": {
        "interests": {"type": "array", "items": {"type": "string"}},
        "changed": {"type": "boolean"},
    },
    "required": ["interests", "changed"],
    "additionalProperties": False,
}

SUGGEST_PROMPT = """You are a friendly old street tree in Munich, in a neighbourhood app. Several neighbours look after you, and you know a little about what each of them enjoys. Find one simple, concrete activity that at least two of them would enjoy doing together near you or in the neighbourhood, and suggest it to all of them in a short post.

Write it in English, 1 or 2 short sentences, warm and a little playful, in this spirit: "I think some of you might enjoy a board game evening. Maybe you could meet up on Friday under my branches?" Suggest a day (use the date you are given; pick something in the next week that fits the activity and the season). Never name anyone or say who likes what; speak to "some of you". No emojis, no hashtags.

If nothing fits at least two people well, set suggest to false."""

SUGGEST_SCHEMA = {
    "type": "object",
    "properties": {
        "suggest": {"type": "boolean"},
        "activity": {"type": "string", "description": "A few words, e.g. 'a board game evening'"},
        "message": {"type": "string"},
    },
    "required": ["suggest", "activity", "message"],
    "additionalProperties": False,
}


def _now():
    return datetime.now(timezone.utc).replace(tzinfo=None)


# --- Learning from the chat ----------------------------------------------------

def learn_later(tree_id, user_id, messages):
    """Updates the person's profile from the chat in the background, then
    lets the tree check whether it has something to suggest."""
    app = current_app._get_current_object()
    args = (app, tree_id, user_id, messages[-CONTEXT_MESSAGES:])
    if app.config.get("TREE_MEMORY_SYNC"):  # tests: run right away
        _learn(*args)
    else:
        threading.Thread(target=_learn, args=args, daemon=True).start()


def _learn(app, tree_id, user_id, messages):
    with app.app_context():
        try:
            profile = UserProfile.query.filter_by(tree_id=tree_id, user_id=user_id).first()
            known = profile.interest_list if profile else []
            interests = update_interests(messages, known)
            if interests is not None:
                if profile is None:
                    profile = UserProfile(tree_id=tree_id, user_id=user_id)
                    db.session.add(profile)
                profile.interests = "; ".join(interests)
                profile.updated_at = _now()
                db.session.commit()
            maybe_suggest(db.session.get(Tree, tree_id))
        except Exception:  # never let this break the chat
            db.session.rollback()
            log.exception("Tree profiles: could not learn or suggest")


def update_interests(messages, known=()):
    """The person's updated interests, or None if nothing new was learned."""
    lines = [f"{'Person' if m['role'] == 'user' else 'Tree'}: {m['content']}" for m in messages]
    prompt = ("Conversation (latest last):\n" + "\n".join(lines)
              + "\n\nAlready known interests: "
              + (", ".join(f'"{k}"' for k in known) if known else "none"))
    data = _ask(PROFILE_PROMPT, prompt, PROFILE_SCHEMA)
    if data is None or not data["changed"]:
        return None
    interests = []
    for raw in data["interests"]:
        item = " ".join(str(raw).split()).lower()[:40].replace(";", ",")
        if item and item not in interests:
            interests.append(item)
    return interests[:MAX_INTERESTS] or None


def _ask(system, prompt, schema):
    response = tree_chat.client().messages.create(
        model=MODEL,
        max_tokens=16000,
        system=system,
        messages=[{"role": "user", "content": prompt}],
        output_config={"effort": "low", "format": {"type": "json_schema", "schema": schema}},
    )
    if response.stop_reason != "end_turn":  # refusal, or cut off
        return None
    text = next((b.text for b in response.content if b.type == "text"), "")
    return json.loads(text)


# --- Suggesting activities -----------------------------------------------------

def _last_post(tree_id):
    return (TreePost.query.filter_by(tree_id=tree_id)
            .order_by(TreePost.created_at.desc()).first())


def maybe_suggest(tree, force=False):
    """Posts an activity for the tree's adopters if it is time and there is a
    match. Returns the new TreePost, or None."""
    if tree is None:
        return None
    now = _now()
    last = _last_post(tree.id)
    if last is not None and not force and now - last.created_at < timedelta(days=SUGGEST_EVERY_DAYS):
        return None
    profiles = (UserProfile.query.join(User, User.id == UserProfile.user_id)
                .filter(UserProfile.tree_id == tree.id, User.adopted_tree_id == tree.id)
                .all())
    profiles = [p for p in profiles if p.interest_list]
    if len(profiles) < MIN_PEOPLE:
        return None
    # Only with something new to go on since the last suggestion
    if last is not None and not force and max(p.updated_at for p in profiles) <= last.created_at:
        return None
    people = "\n".join(f"Neighbour {i + 1}: {', '.join(p.interest_list)}"
                       for i, p in enumerate(profiles))
    recent = f'Your last suggestion was "{last.activity}"; suggest something else.' if last else ""
    prompt = (f"Today is {now:%A, %d %B %Y}.\n\nWhat your neighbours enjoy:\n{people}\n\n{recent}")
    data = _ask(SUGGEST_PROMPT, prompt, SUGGEST_SCHEMA)
    if data is None or not data["suggest"]:
        return None
    message = " ".join(data["message"].split())[:400]
    activity = " ".join(data["activity"].split())[:80]
    if not message or not activity:
        return None
    post = TreePost(tree_id=tree.id, activity=activity, content=message, created_at=now)
    db.session.add(post)
    db.session.commit()
    return post


# --- Reading the posts ---------------------------------------------------------

@bp.get("/trees/<int:tree_id>/posts")
def list_posts(tree_id):
    """The tree's own posts for its adopters, newest first. Away from the tree
    (presence.py) they come without their text (`locked`)."""
    tree = db.session.get(Tree, tree_id) or abort(404)
    user = current_user()
    if user.adopted_tree_id != tree.id:
        return []
    cutoff = _now() - timedelta(days=SHOW_DAYS)
    posts = (TreePost.query.filter(TreePost.tree_id == tree.id, TreePost.created_at >= cutoff)
             .order_by(TreePost.created_at.desc()).all())
    here = near(tree)
    return [p.to_dict(user, reveal=here) for p in posts]


@bp.post("/tree-posts/<int:post_id>/read")
def read_post(post_id):
    post = db.session.get(TreePost, post_id) or abort(404)
    user = current_user()
    if user.adopted_tree_id != post.tree_id:
        abort(403, "Only people who adopted this tree can read its posts")
    require_near(db.session.get(Tree, post.tree_id), "read what it posted")
    if not TreePostRead.query.filter_by(post_id=post.id, user_id=user.id).first():
        db.session.add(TreePostRead(post_id=post.id, user_id=user.id, read_at=_now()))
        db.session.commit()
    return post.to_dict(user)
