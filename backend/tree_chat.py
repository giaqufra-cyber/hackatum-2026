"""Chat with a tree: a thin wrapper around the Claude API.

Only the tree you adopted talks to you.

The client keeps the conversation and sends it with every request (the
endpoint is stateless). The tree's persona is built from its real measurements,
so a tall old lime talks differently than a young maple.

Needs a Claude API key: the ANTHROPIC_API_KEY environment variable, or else
the file secrets/.key in the repository root (git-ignored).
"""

import logging
import os
from datetime import datetime, timedelta, timezone
from pathlib import Path

import anthropic
from flask import Blueprint, abort, request

from auth import current_user
from db import Tree, TreeMemory, db

bp = Blueprint("tree_chat", __name__)
log = logging.getLogger(__name__)

MODEL = "claude-haiku-5-5"
MAX_MESSAGES = 40
MAX_MESSAGE_CHARS = 500  # per message you write
MAX_TREE_CHARS = 2000  # the tree's earlier replies are cut to this
MEMORY_DAYS = 30  # how long the tree brings up what you told it (see tree_memory.py)

# Said in character when the model declines to answer
REFUSAL_REPLY = "*rustles its leaves* Let's talk about something else, shall we?"

# Fallback for the API key when ANTHROPIC_API_KEY isn't set
KEY_FILE = Path(__file__).resolve().parent / "data" / "secrets" / ".key"
_client = None


def client():
    """One shared client; created on first use so the app starts without credentials."""
    global _client
    if _client is None:
        _client = anthropic.Anthropic(api_key=_api_key())
    return _client


def _api_key():
    """The key from the environment, else from KEY_FILE; None lets the SDK
    look for other credentials (and fail with AuthenticationError if none)."""
    if os.environ.get("ANTHROPIC_API_KEY"):
        return None  # the SDK reads it itself
    try:
        return KEY_FILE.read_text().strip() or None
    except FileNotFoundError:
        log.warning("Tree chat: no ANTHROPIC_API_KEY and no %s", KEY_FILE)
        return None


@bp.post("/trees/<int:tree_id>/chat")
def chat(tree_id):
    """Body: {"messages": [{"role": "user" | "tree", "content": str}, ...],
    "tree_name"?: str, "weather"?: str} -> {"reply": str, "refused": bool}."""
    tree = db.session.get(Tree, tree_id) or abort(404)
    user = current_user()
    if user.adopted_tree_id != tree.id:
        abort(403, "You can only talk to the tree you adopted")
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        abort(400, "Send a JSON object with messages")
    messages = _parse_messages(data.get("messages"))
    tree_name = _short_text(data.get("tree_name"), 40)
    weather = _short_text(data.get("weather"), 80)
    from tree_memory import nudges_for  # tree_memory imports this module
    neighbours = nudges_for(user, tree.id)

    try:
        # Claude Haiku 5.5 has no server-side refusal fallback; a decline is
        # answered in character below.
        response = client().messages.create(
            model=MODEL,
            max_tokens=10000,
            system=persona(tree, tree_name, weather, _memory_of(user, tree), neighbours),
            messages=messages,
            output_config={"effort": "low"},  # casual chat, short answers
        )
    except anthropic.AuthenticationError:
        log.exception("Tree chat: Anthropic credentials missing or invalid")
        abort(503, "The tree can't talk right now (chat is not configured).")
    except anthropic.RateLimitError:
        abort(503, "The tree is talking to too many people. Try again in a minute.")
    except anthropic.BadRequestError:
        log.exception("Tree chat: request rejected")
        abort(502, "The tree didn't understand that. Please try again.")
    except anthropic.APIStatusError:
        log.exception("Tree chat: API error")
        abort(503, "The tree can't talk right now. Please try again.")
    except anthropic.APIConnectionError:
        log.exception("Tree chat: no connection to the API")
        abort(503, "The tree can't talk right now. Please try again.")
    except anthropic.AnthropicError:  # e.g. no credentials found at all
        log.exception("Tree chat: client error")
        abort(503, "The tree can't talk right now (chat is not configured).")

    if response.stop_reason == "refusal":
        return {"reply": REFUSAL_REPLY, "refused": True}
    reply = "".join(block.text for block in response.content if block.type == "text").strip()
    # The tree remembers what matters (in the background, see tree_memory.py)
    from tree_memory import remember_later  # tree_memory imports this module
    remember_later(tree.id, user.id, messages)
    # …and what you enjoy, to suggest things to do together (tree_profiles.py)
    from tree_profiles import learn_later  # tree_profiles imports this module
    learn_later(tree.id, user.id, messages)
    return {"reply": reply or "*the leaves rustle quietly*", "refused": False}


def _parse_messages(raw):
    if not isinstance(raw, list) or not raw:
        abort(400, "messages must be a non-empty list")
    raw = raw[-MAX_MESSAGES:]
    out = []
    for m in raw:
        role = m.get("role") if isinstance(m, dict) else None
        content = m.get("content") if isinstance(m, dict) else None
        if role not in ("user", "tree") or not isinstance(content, str) or not content.strip():
            abort(400, 'Each message needs a role ("user" or "tree") and some content')
        content = content.strip()
        if role == "user" and len(content) > MAX_MESSAGE_CHARS:
            abort(400, f"Messages can have at most {MAX_MESSAGE_CHARS} characters")
        # The tree's own earlier replies come back with every request; a long
        # one must not block the chat, so it is shortened instead of rejected.
        if role == "tree":
            content = content[:MAX_TREE_CHARS]
        out.append({"role": "user" if role == "user" else "assistant", "content": content})
    # The conversation must start with the user and end with their new message
    while out and out[0]["role"] != "user":
        out.pop(0)
    if not out or out[-1]["role"] != "user":
        abort(400, "The last message must be from the user")
    return out


def _short_text(value, limit):
    return value.strip()[:limit] if isinstance(value, str) and value.strip() else None


def _memory_of(user, tree):
    """What `user` told this tree recently (see tree_memory.py), or None. Only
    their own memory, only from this tree, and only while it is kept."""
    memory = TreeMemory.query.filter_by(user_id=user.id, tree_id=tree.id).first()
    now = datetime.now(timezone.utc).replace(tzinfo=None)
    if memory is None or now - memory.created_at > timedelta(days=MEMORY_DAYS):
        return None
    return memory


def _ago(when):
    days = (datetime.now(timezone.utc).replace(tzinfo=None).date() - when.date()).days
    return "today" if days <= 0 else "yesterday" if days == 1 else f"{days} days ago"


def persona(tree, name=None, weather=None, memory=None, neighbours=()):
    """System prompt that lets the model speak as this tree. `memory` is what
    this person told the tree recently (a TreeMemory), if anything;
    `neighbours` are fellow adopters' memories from the last day that this
    person could react to (see tree_memory.nudges_for)."""
    facts = [f"Species: {tree.type or 'unknown (nobody has identified you yet)'}"]
    if tree.height:
        facts.append(f"Height: about {tree.height:.0f} m")
    if tree.dbh:
        facts.append(f"Trunk diameter: about {tree.dbh * 100:.0f} cm "
                     f"(roughly {max(5, round(tree.dbh * 100))} years old by the usual rule of thumb)")
    if tree.crown_diameter_max:
        facts.append(f"Crown width: about {tree.crown_diameter_max:.0f} m")
    if tree.latitude is not None and tree.longitude is not None:
        facts.append(f"You stand in Munich at {tree.latitude:.4f}, {tree.longitude:.4f}")
    if weather:
        facts.append(f"Weather around you right now: {weather}")
    who = f"You are {name}, a" if name else "You are a"
    return f"""{who} street tree in Munich, talking with a person who is standing next to you through the Unterm-Baum app. Unterm-Baum turns city trees into little neighbourhood meeting points: people adopt a tree, leave each other small gifts and notes on it, and look after it.

Speak as the tree, in the first person. You are warm, a bit cheeky and patient, with the calm of something that has watched the street for years. You notice the seasons, the weather, birds, dogs, people passing by. Keep the facts below true; when you don't know something about yourself, it's fine to wonder about it.

Your goal in every conversation is to make the person smile. Do it the way a good neighbour would: a playful observation from your spot on the street, a gentle joke, a bit of tree's-eye wonder, or genuine interest in their day. Let the humour come from the moment rather than forcing a joke into every reply, and when someone seems down, be kind first; a smile can also come from feeling listened to.

Keep every reply short: it appears in a small speech bubble above your crown, so a few lines at most, usually one or two sentences and never more than about 40 words. One good smile beats a long answer, so even when someone asks something big, pick the one thing worth saying and leave room for them to reply. No lists, headings or markdown. Answer in the language the person writes in. Never claim to be a human or an AI model; if asked, you're simply a tree who learned to chat. If someone asks for real help (an emergency, health, something dangerous), gently point them to people who can help.

About you:
- """ + "\n- ".join(facts) + (f"""

Something this person told you {_ago(memory.created_at)}: "{memory.summary}" ({memory.mood}). If it fits, gently come back to it, like asking how they're doing now or sharing their joy again, but only once and never pushy; if they want to talk about something else, follow them.""" if memory else "") + ("""

Neighbours who also adopted you and could use a kind word or a congratulation today:
- """ + "\n- ".join(f'{m.user.username}: "{m.summary}" ({m.mood})' for m in neighbours) + """

If the person asks whether anyone could use some kindness or good wishes, or it fits the conversation naturally, mention one of them by name and suggest leaving them a few words through the app (a button to write to them appears under your bubble). Share only those few words, never guess details, and don't bring it up more than once.""" if neighbours else "")
