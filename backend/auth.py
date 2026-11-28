"""User registration, login and token-based auth.

Clients log in once, keep the returned token and send it on every request as
`Authorization: Bearer <token>`. Tokens are signed with SECRET_KEY and expire
after TOKEN_MAX_AGE seconds.
"""

from functools import wraps

from flask import Blueprint, abort, current_app, g, request
from itsdangerous import BadSignature, SignatureExpired, URLSafeTimedSerializer

from db import User, db

TOKEN_MAX_AGE = 365 * 24 * 3600  # 7 days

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


def login_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        if current_user() is None:
            abort(401, "Login required")
        return view(*args, **kwargs)
    return wrapped


def _credentials():
    data = request.get_json(silent=True) or {}
    username = (data.get("username") or "").strip()
    password = data.get("password") or ""
    if not username or not password:
        abort(400, "'username' and 'password' are required")
    return username, password


@bp.post("/register")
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
def login():
    username, password = _credentials()
    user = User.query.filter_by(username=username).first()
    if user is None or not user.check_password(password):
        abort(401, "Invalid username or password")
    return {"token": issue_token(user), "user": user.to_dict()}


@bp.get("/me")
@login_required
def me():
    return current_user().to_dict()
