"""User registration, login and token-based auth.

Clients log in once, keep the returned token and send it on every request as
`Authorization: Bearer <token>`. Tokens are signed with SECRET_KEY and expire
after TOKEN_MAX_AGE seconds.
"""

from flask import Blueprint, abort, current_app, g, request
from itsdangerous import BadSignature, SignatureExpired, URLSafeTimedSerializer

from db import User, db

TOKEN_MAX_AGE = 365 * 24 * 3600  # 365 days

bp = Blueprint("auth", __name__, url_prefix="/auth")


def _serializer():
    return URLSafeTimedSerializer(current_app.config["SECRET_KEY"], salt="auth-token")


def issue_token(user):
    return _serializer().dumps({"uid": user.id})


def current_user():
    """The logged-in User for this request, or None."""
    if "user" not in g:
        g.user = None
        header = request.headers.get("Authorization", "")
        if header.startswith("Bearer "):
            try:
                data = _serializer().loads(header[7:], max_age=TOKEN_MAX_AGE)
                g.user = db.session.get(User, data["uid"])
            except (BadSignature, SignatureExpired):
                pass
    return g.user


_token_exempt_blueprints = set()


def public(view):
    """Mark a view as reachable without login. Every other view requires a token."""
    view.is_public = True
    return view


def token_exempt(blueprint):
    """Skip the token check for a whole blueprint that does its own auth (e.g. the admin panel)."""
    _token_exempt_blueprints.add(blueprint.name)
    return blueprint


def require_login():
    """before_request hook: reject requests without a valid token unless the view is @public."""
    if request.method == "OPTIONS" or request.endpoint is None:
        return  # CORS preflight, or unknown route -> let Flask answer (404/405)
    if request.blueprint in _token_exempt_blueprints:
        return
    view = current_app.view_functions.get(request.endpoint)
    if getattr(view, "is_public", False):
        return
    if current_user() is None:
        abort(401, "Login required")


def _credentials():
    data = request.get_json(silent=True) or {}
    username = (data.get("username") or "").strip()
    password = data.get("password") or ""
    if not username or not password:
        abort(400, "'username' and 'password' are required")
    return username, password


@bp.post("/register")
@public
def register():
    username, password = _credentials()
    if len(password) < 8:
        abort(400, "Password must be at least 8 characters")
    if User.query.filter_by(username=username).first():
        abort(409, "Username already taken")
    user = User(username=username)
    user.set_password(password)
    db.session.add(user)
    db.session.commit()
    return {"token": issue_token(user), "user": user.to_dict()}, 201


@bp.post("/login")
@public
def login():
    username, password = _credentials()
    user = User.query.filter_by(username=username).first()
    if user is None or not user.check_password(password):
        abort(401, "Invalid username or password")
    return {"token": issue_token(user), "user": user.to_dict()}


@bp.get("/me")
def me():
    return current_user().to_dict()
