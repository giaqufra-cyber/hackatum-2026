import hashlib
import os
from datetime import datetime, timezone
from pathlib import Path

import click
from flask import Flask, Response, abort, request, send_from_directory

import admin
import auth
import gifts
import shops
import messages
import notifications
import tree_chat
import tree_memory
import tree_profiles
import weather
from auth import current_user
from db import (PROFILE_PICTURES, Notification, Tree, User, create_tree, db, trees_within,
                upgrade_schema)
from importer import import_csv, link_models
from scripts.stylize import (DEFAULT_DETAIL, DETAIL_LEVELS, MODEL_MODES, base_season,
                             build_stylized_glb, resolve_mode)
from envelopes import MAX_ENVELOPES
from gift_scene import ITEMS as GIFT_ITEMS, MAX_GIFTS
from weather_scene import KINDS as WEATHER_KINDS, TIMES


app = Flask(__name__)
app.config["SQLALCHEMY_DATABASE_URI"] = os.environ.get(
    "DATABASE_URL", "sqlite:///" + os.path.join(app.root_path, "trees.db")
)
# Signs auth tokens. Set a real random value via env outside local development.
app.config["SECRET_KEY"] = os.environ.get("SECRET_KEY", "dev-only-insecure-key")
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"  # admin panel session cookie
# Where .glb tree models are stored; Tree.model_path is relative to this
app.config["MODELS_DIR"] = os.environ.get("MODELS_DIR", os.path.join(app.root_path, "data"))
app.register_blueprint(auth.bp)
app.register_blueprint(admin.bp)
app.register_blueprint(gifts.bp)
app.register_blueprint(messages.bp)
app.register_blueprint(notifications.bp)
app.register_blueprint(tree_chat.bp)
app.register_blueprint(tree_memory.bp)
app.register_blueprint(tree_profiles.bp)
app.register_blueprint(weather.bp)
app.register_blueprint(shops.bp)
db.init_app(app)
# Every route requires a valid token unless decorated with @auth.public
app.before_request(auth.require_login)


@app.after_request
def add_cors_headers(response):
    """Let the Flutter web app (served from another localhost port) call the API.

    Auth uses a Bearer token, not cookies, so a wildcard origin is safe here.
    """
    response.headers["Access-Control-Allow-Origin"] = "*"
    response.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type"
    response.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS"
    return response

with app.app_context():
    db.create_all()
    upgrade_schema()


@app.route("/")
def index():
    return {"status": "ok"}


@app.get("/trees")
def list_trees():
    query = Tree.query
    if tree_type := request.args.get("type"):
        query = query.filter_by(type=tree_type)

    # Optional radius search: /trees?lat=48.26&lon=11.67&radius=500 (metres)
    lat = request.args.get("lat", type=float)
    lon = request.args.get("lon", type=float)
    radius = request.args.get("radius", type=float)
    if None not in (lat, lon, radius):
        return [{**t.to_dict(), "distance_m": round(d, 1)}
                for t, d in trees_within(lat, lon, radius, query)]

    # Optional bounding box (what a map shows): /trees?south=48.14&west=11.55&north=48.15&east=11.57
    box = [request.args.get(k, type=float) for k in ("south", "west", "north", "east")]
    if any(v is not None for v in box):
        if None in box:
            abort(400, "A bounding box needs all of south, west, north and east")
        south, west, north, east = box
        query = query.filter(Tree.latitude.between(south, north),
                             Tree.longitude.between(west, east))

    return [t.to_dict() for t in query.all()]


@app.get("/trees/<int:tree_id>")
def get_tree(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    return tree.to_dict(include_profile=True)


@app.get("/trees/<int:tree_id>/model")
def get_tree_model(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    detail = request.args.get("detail", DEFAULT_DETAIL)
    if detail not in DETAIL_LEVELS:
        abort(400, f"detail must be one of: {', '.join(DETAIL_LEVELS)}")
    ground = request.args.get("ground", "true").lower() not in ("false", "0", "no")
    requested_mode = request.args.get("mode")
    try:
        mode = resolve_mode(requested_mode)
    except ValueError as exc:
        abort(400, str(exc))
    sky = request.args.get("weather") or None  # e.g. the `kind` from GET /weather
    if sky is not None and sky not in WEATHER_KINDS:
        abort(400, f"weather must be one of: {', '.join(WEATHER_KINDS)}")
    try:
        intensity = float(request.args.get("intensity", 0.6))
    except ValueError:
        abort(400, "intensity must be a number between 0 and 1")
    night = request.args.get("night", "false").lower() in ("true", "1", "yes")
    time = request.args.get("time") or ("night" if night else "day")
    if time not in TIMES:
        abort(400, f"time must be one of: {', '.join(TIMES)}")
    try:
        envelopes = int(request.args.get("envelopes", 0))  # notes on the tree
        personal = int(request.args.get("personal", 0))  # personal messages (red)
        tree_posts = int(request.args.get("tree", 0))  # the tree's own posts (green)
    except ValueError:
        envelopes = personal = tree_posts = -1
    if (min(envelopes, personal, tree_posts) < 0
            or envelopes + personal + tree_posts > MAX_ENVELOPES):
        abort(400, f"envelopes, personal and tree must be whole numbers, "
                   f"together at most {MAX_ENVELOPES}")
    gifts = [g for g in request.args.get("gifts", "").split(",") if g]  # oldest first
    if len(gifts) > MAX_GIFTS or any(g not in GIFT_ITEMS for g in gifts):
        abort(400, f"gifts must be up to {MAX_GIFTS} of: {', '.join(GIFT_ITEMS)}")
    birds = request.args.get("birds", "true").lower() not in ("false", "0", "no")
    glb = build_stylized_glb(tree, detail, ground, mode=mode, weather=sky,
                             intensity=intensity, time=time, envelopes=envelopes,
                             personal=personal, tree_posts=tree_posts, gifts=gifts,
                             birds=birds)
    response = Response(glb, mimetype="model/gltf-binary",
                        headers={"X-Tree-Season": base_season(mode), "X-Tree-Mode": mode})
    response.access_control_expose_headers = ["X-Tree-Season", "X-Tree-Mode", "ETag"]
    if requested_mode is None:
        response.cache_control.no_cache = True
    # Clients that kept a model send its ETag back (If-None-Match) and get a
    # 304 without the file when nothing changed
    response.set_etag(hashlib.sha256(glb).hexdigest()[:32])
    return response.make_conditional(request)


@app.post("/trees")
def add_tree():
    data = request.get_json()
    if not data or "type" not in data:
        abort(400, "JSON body with a 'type' field is required")
    return create_tree(data, owner=current_user()).to_dict(include_profile=True), 201


@app.delete("/trees/<int:tree_id>")
def delete_tree(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    user = current_user()
    if tree.owner_id != user.id and not user.is_admin:
        abort(403, "You can only delete your own trees")
    db.session.delete(tree)
    db.session.commit()
    return "", 204


@app.post("/trees/<int:tree_id>/adopt")
def adopt_tree(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    user = current_user()
    if user.adopted_tree_id == tree.id:
        return {"user": user.to_dict(), "tree": tree.to_dict()}
    if user.adopted_tree_id is not None:
        abort(409, f"You already adopted tree {user.adopted_tree_id}; un-adopt it first")
    recipients = User.query.filter(User.adopted_tree_id == tree.id, User.id != user.id).all()
    user.adopted_tree = tree
    db.session.add_all([Notification(user_id=recipient.id, actor_id=user.id, tree_id=tree.id,
                                     type="new_adopter") for recipient in recipients])
    user.adopted_at = datetime.now(timezone.utc).replace(tzinfo=None)  # naive UTC, as SQLite stores it
    db.session.commit()
    db.session.refresh(tree)  # update adopter_count
    return {"user": user.to_dict(), "tree": tree.to_dict()}, 201


@app.delete("/trees/<int:tree_id>/adopt")
def unadopt_tree(tree_id):
    user = current_user()
    if user.adopted_tree_id != tree_id:
        abort(404, "You haven't adopted this tree")
    user.adopted_tree = None
    user.adopted_at = None
    db.session.commit()
    return "", 204


@app.get("/trees/<int:tree_id>/adopters")
def tree_adopters(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    return [{"id": u.id, "username": u.username, "adopted_at": u.to_dict()["adopted_at"],
             "profile_picture_path": u.profile_picture_path}
            for u in sorted(tree.adopters, key=lambda u: (u.adopted_at or datetime.min, u.id))]


@app.get("/static/profile_pictures/<filename>")
@auth.public
def profile_picture(filename):
    if filename not in PROFILE_PICTURES:
        abort(404)
    return send_from_directory(Path(app.root_path) / "data/static/profile_pictures", filename,
                               max_age=3600)


@app.cli.command("import-csv")
@click.argument("csv_path", type=click.Path(exists=True, dir_okay=False))
def import_csv_command(csv_path):
    """Import/update trees from a TreeML CSV and link .glb models in MODELS_DIR."""
    created, updated, linked = import_csv(csv_path, app.config["MODELS_DIR"])
    print(f"Imported trees: {created} new, {updated} updated, {linked} with a 3D model.")


@app.cli.command("suggest-activities")
@click.option("--force", is_flag=True, help="Ignore the waiting time between suggestions")
def suggest_activities_command(force):
    """Let every tree with enough known interests suggest an activity now."""
    from db import UserProfile
    posted = 0
    for (tree_id,) in db.session.query(UserProfile.tree_id).distinct():
        post = tree_profiles.maybe_suggest(db.session.get(Tree, tree_id), force=force)
        if post:
            posted += 1
            click.echo(f"Tree {tree_id}: {post.content}")
    click.echo(f"{posted} new suggestions.")


@app.cli.command("seed-demo")
@click.option("--reset", is_flag=True, help="Remove the demo users and their content first")
def seed_demo_command(reset):
    """Add demo users in Garching and the city centre, with gifts and messages."""
    import seed_demo
    if seed_demo.seeded():
        if not reset:
            click.echo("Demo data is already there (use --reset to add it again).")
            return
        seed_demo.reset()
    click.echo("Added " + seed_demo.seed())


@app.cli.command("link-models")
def link_models_command():
    """Rescan MODELS_DIR: link new .glb files to their trees and clear missing ones."""
    linked, cleared = link_models(app.config["MODELS_DIR"])
    db.session.commit()
    print(f"{linked} trees have a 3D model ({cleared} missing files unlinked).")


@app.cli.command("export-cute")
@click.option("--out", "out_dir", type=click.Path(file_okay=False, path_type=Path),
              help="Output folder (default: MODELS_DIR/stylized)")
@click.option("--detail", type=click.Choice(list(DETAIL_LEVELS)), default=DEFAULT_DETAIL,
              show_default=True, help="Polygon density")
@click.option("--ground/--no-ground", default=True, show_default=True,
              help="Add the seasonal ground tile")
@click.option("--mode", "modes", type=click.Choice(MODEL_MODES), multiple=True,
              help="Export a selected mode. Repeat to select multiple modes. Default: all modes.")
def export_cute_command(out_dir, detail, ground, modes):
    """Write seasonal and festival .glb models to one folder per tree."""
    out_dir = out_dir or Path(app.config["MODELS_DIR"]) / "stylized"
    out_dir.mkdir(parents=True, exist_ok=True)
    modes = tuple(dict.fromkeys(modes or MODEL_MODES))
    count = 0
    for tree in Tree.query.order_by(Tree.id).yield_per(100):
        stem = tree.tree_code or f"tree_{tree.id}"
        if Path(stem).name != stem:
            stem = f"tree_{tree.id}"
        tree_dir = out_dir / f"{stem}_cute"
        tree_dir.mkdir(exist_ok=True)
        for mode in modes:
            path = tree_dir / f"{mode}.glb"
            path.write_bytes(build_stylized_glb(tree, detail, ground, mode=mode))
            count += 1
    click.echo(f"Wrote {count} tree models ({detail} detail) to {out_dir}")


@app.cli.command("make-admin")
@click.argument("username")
def make_admin_command(username):
    """Give a user admin rights, creating the user (with a password prompt) if needed."""
    user = User.by_name(username)
    if user is None:
        user = User(username=username)
        user.set_password(click.prompt("Password", hide_input=True, confirmation_prompt=True))
        db.session.add(user)
    user.is_admin = True
    db.session.commit()
    print(f"'{username}' is now an admin. Sign in at /admin.")


@app.cli.command("seed")
def seed():
    """Insert a small example tree."""
    create_tree({"type": "Quercus robur", "latitude": 48.2625, "longitude": 11.6681,
                 "height": 6.0, "dbh": 0.3})
    print("Seeded example tree.")


if __name__ == "__main__":
    app.run(debug=True, port=5001)
