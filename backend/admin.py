"""Browser-based admin panel at /admin for managing users and trees.

Uses a session cookie instead of API tokens, so it is exempt from the global
token check and enforces its own rule: only users with is_admin may sign in.
All POST forms carry a CSRF token stored in the session.
"""

import secrets

from flask import (Blueprint, Response, abort, current_app, flash, g, redirect, render_template,
                   request, send_from_directory, session, url_for)
from sqlalchemy import func
from sqlalchemy.orm import joinedload

import auth
from db import MEASUREMENT_FIELDS, Message, Notification, Tree, User, db
from scripts.stylize import (DEFAULT_DETAIL, DETAIL_LEVELS, FESTIVAL_SEASONS, base_season,
                             build_stylized_glb, resolve_mode)

bp = auth.token_exempt(Blueprint("admin", __name__, url_prefix="/admin"))

TREES_PER_PAGE = 50
EDITABLE_TEXT_FIELDS = ("type", "project_id", "notes")


def csrf_token():
    if "csrf" not in session:
        session["csrf"] = secrets.token_hex(16)
    return session["csrf"]


@bp.app_context_processor
def inject_csrf():
    return {"csrf_token": csrf_token}


@bp.before_request
def check_admin():
    if request.method == "POST" and request.form.get("csrf") != session.get("csrf"):
        abort(400, "Invalid CSRF token, reload the page and try again")
    g.admin = None
    if uid := session.get("admin_uid"):
        user = db.session.get(User, uid)
        if user is not None and user.is_admin:
            g.admin = user
    if g.admin is None and request.endpoint != "admin.login":
        return redirect(url_for("admin.login"))


@bp.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        user = User.query.filter_by(username=request.form.get("username", "").strip()).first()
        if user is None or not user.check_password(request.form.get("password", "")):
            flash("Invalid username or password", "error")
        elif not user.is_admin:
            flash("This account is not an admin", "error")
        else:
            session.clear()
            session["admin_uid"] = user.id
            return redirect(url_for("admin.dashboard"))
    return render_template("admin/login.html")


@bp.post("/logout")
def logout():
    session.clear()
    return redirect(url_for("admin.login"))


@bp.get("/")
def dashboard():
    stats = {
        "Users": User.query.count(),
        "Admins": User.query.filter_by(is_admin=True).count(),
        "Trees": Tree.query.count(),
        "Messages": Message.query.count(),
        "Notifications": Notification.query.count(),
        "Unread notifications": Notification.query.filter_by(is_read=False).count(),
        "Trees with 3D model": Tree.query.filter(Tree.model_path.isnot(None)).count(),
        "Trees without location": Tree.query.filter(Tree.latitude.is_(None)).count(),
    }
    species = (db.session.query(Tree.type, func.count(Tree.id))
               .group_by(Tree.type).order_by(func.count(Tree.id).desc()).limit(10).all())
    return render_template("admin/dashboard.html", stats=stats, species=species)


# --- Users -------------------------------------------------------------------

@bp.get("/users")
def users():
    return render_template("admin/users.html", users=User.query.order_by(User.id).all())


@bp.post("/users")
def create_user():
    username = request.form.get("username", "").strip()
    password = request.form.get("password", "")
    if not username or len(password) < 8:
        flash("Username and a password of at least 8 characters are required", "error")
    elif User.query.filter_by(username=username).first():
        flash(f"Username '{username}' is already taken", "error")
    else:
        user = User(username=username, is_admin=bool(request.form.get("is_admin")))
        user.set_password(password)
        db.session.add(user)
        db.session.commit()
        flash(f"Created user '{username}'", "ok")
    return redirect(url_for("admin.users"))


def _get_other_user(user_id):
    user = db.session.get(User, user_id) or abort(404)
    if user.id == g.admin.id:
        flash("You can't do that to your own account", "error")
        return None
    return user


@bp.post("/users/<int:user_id>/toggle-admin")
def toggle_admin(user_id):
    if user := _get_other_user(user_id):
        user.is_admin = not user.is_admin
        db.session.commit()
        flash(f"'{user.username}' is {'now' if user.is_admin else 'no longer'} an admin", "ok")
    return redirect(url_for("admin.users"))


@bp.post("/users/<int:user_id>/password")
def reset_password(user_id):
    user = db.session.get(User, user_id) or abort(404)
    password = request.form.get("password", "")
    if len(password) < 8:
        flash("Password must be at least 8 characters", "error")
    else:
        user.set_password(password)
        db.session.commit()
        flash(f"Password for '{user.username}' changed", "ok")
    return redirect(url_for("admin.users"))


@bp.post("/users/<int:user_id>/delete")
def delete_user(user_id):
    if user := _get_other_user(user_id):
        db.session.delete(user)  # their trees stay, with owner_id set to NULL
        db.session.commit()
        flash(f"Deleted user '{user.username}'", "ok")
    return redirect(url_for("admin.users"))


# --- Trees -------------------------------------------------------------------

@bp.get("/trees")
def trees():
    q = request.args.get("q", "").strip()
    query = Tree.query.order_by(Tree.id)
    if q:
        like = f"%{q}%"
        query = query.filter(Tree.tree_code.ilike(like) | Tree.type.ilike(like)
                             | Tree.neighborhood.ilike(like))
    page = query.paginate(page=request.args.get("page", 1, type=int),
                          per_page=TREES_PER_PAGE, error_out=False)
    return render_template("admin/trees.html", page=page, q=q)


@bp.route("/trees/<int:tree_id>", methods=["GET", "POST"])
def tree_detail(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    if request.method == "POST":
        # Only fields present in the form are updated; an empty input clears the value
        try:
            values = {f: float(v) if (v := request.form[f].strip()) else None
                      for f in MEASUREMENT_FIELDS if f in request.form}
        except ValueError:
            flash("Measurements must be numbers (or empty)", "error")
        else:
            for f in EDITABLE_TEXT_FIELDS:
                if f in request.form:
                    setattr(tree, f, request.form[f].strip() or None)
            for f, v in values.items():
                setattr(tree, f, v)
            db.session.commit()
            flash("Tree saved", "ok")
        return redirect(url_for("admin.tree_detail", tree_id=tree.id))
    return render_template("admin/tree.html", tree=tree, festival_modes=FESTIVAL_SEASONS,
                           text_fields=EDITABLE_TEXT_FIELDS, measurement_fields=MEASUREMENT_FIELDS)


@bp.get("/trees/<int:tree_id>/model")
def tree_model(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    if request.args.get("style") == "cute":
        detail = request.args.get("detail", DEFAULT_DETAIL)
        if detail not in DETAIL_LEVELS:
            abort(400)
        try:
            mode = resolve_mode(request.args.get("mode"))
        except ValueError as exc:
            abort(400, str(exc))
        return Response(build_stylized_glb(tree, detail, mode=mode), mimetype="model/gltf-binary",
                        headers={"X-Tree-Season": base_season(mode), "X-Tree-Mode": mode,
                                 "Content-Disposition":
                                 f"attachment; filename=tree_{tree.id}_cute_{mode}_{detail}.glb"})
    if tree.model_path is None:
        abort(404)
    return send_from_directory(current_app.config["MODELS_DIR"], tree.model_path,
                               mimetype="model/gltf-binary", as_attachment=True)


@bp.post("/trees/<int:tree_id>/delete")
def delete_tree(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    db.session.delete(tree)
    db.session.commit()
    flash(f"Deleted tree #{tree_id}", "ok")
    return redirect(url_for("admin.trees"))


# --- Messages ----------------------------------------------------------------

@bp.get("/messages")
def messages():
    q = request.args.get("q", "").strip()
    tree_id = request.args.get("tree_id", type=int)
    query = Message.query.join(Message.author).join(Message.tree).options(
        joinedload(Message.author), joinedload(Message.tree))
    if q:
        like = f"%{q}%"
        matches = Message.content.ilike(like) | User.username.ilike(like) | Tree.tree_code.ilike(like)
        if q.isascii() and q.isdecimal() and len(q) < 19:
            matches = matches | (Tree.id == int(q))
        query = query.filter(matches)
    if tree_id is not None:
        query = query.filter(Message.tree_id == tree_id)
    messages = query.order_by(Message.created_at.desc(), Message.id.desc()).all()
    return render_template("admin/messages.html", messages=messages, q=q, tree_id=tree_id)


@bp.post("/messages/<int:message_id>/delete")
def delete_message(message_id):
    message = db.session.get(Message, message_id) or abort(404)
    db.session.delete(message)
    db.session.commit()
    flash(f"Deleted message #{message_id}", "ok")
    return redirect(url_for("admin.messages"))


@bp.get("/notifications")
def notifications():
    recipient = request.args.get("recipient", "").strip()
    event_type = request.args.get("type", "")
    read = request.args.get("read", "")
    query = Notification.query.join(Notification.recipient).options(
        joinedload(Notification.recipient), joinedload(Notification.actor), joinedload(Notification.tree))
    if recipient:
        query = query.filter(User.username.ilike(f"%{recipient}%"))
    if event_type in ("new_message", "new_adopter"):
        query = query.filter_by(type=event_type)
    if read in ("true", "false"):
        query = query.filter_by(is_read=read == "true")
    rows = query.order_by(Notification.created_at.desc(), Notification.id.desc()).all()
    return render_template("admin/notifications.html", notifications=rows,
                           recipient=recipient, event_type=event_type, read=read)
