import os
from datetime import datetime, timezone

import click
from flask import Flask, Response, abort, request, send_from_directory

import admin
import auth
import messages
import notifications
from auth import current_user
from db import Notification, Tree, User, create_tree, db, trees_within
from importer import import_csv, link_models
from stylize import DETAIL_LEVELS, DEFAULT_DETAIL, build_stylized_glb
from weather_scene import KINDS as WEATHER_KINDS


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
app.register_blueprint(messages.bp)
app.register_blueprint(notifications.bp)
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
    weather = request.args.get("weather") or None
    if weather is not None and weather not in WEATHER_KINDS:
        abort(400, f"weather must be one of: {', '.join(WEATHER_KINDS)}")
    try:
        intensity = float(request.args.get("intensity", 0.6))
    except ValueError:
        abort(400, "intensity must be a number between 0 and 1")
    night = request.args.get("night", "false").lower() in ("true", "1", "yes")
    glb = build_stylized_glb(tree, detail, ground, weather, intensity, night)
    return Response(glb, mimetype="model/gltf-binary")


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
    return [{"id": u.id, "username": u.username, "adopted_at": u.to_dict()["adopted_at"]}
            for u in sorted(tree.adopters, key=lambda u: (u.adopted_at or datetime.min, u.id))]


@app.cli.command("import-csv")
@click.argument("csv_path", type=click.Path(exists=True, dir_okay=False))
def import_csv_command(csv_path):
    """Import/update trees from a TreeML CSV and link .glb models in MODELS_DIR."""
    created, updated, linked = import_csv(csv_path, app.config["MODELS_DIR"])
    print(f"Imported trees: {created} new, {updated} updated, {linked} with a 3D model.")


@app.cli.command("link-models")
def link_models_command():
    """Rescan MODELS_DIR: link new .glb files to their trees and clear missing ones."""
    linked, cleared = link_models(app.config["MODELS_DIR"])
    db.session.commit()
    print(f"{linked} trees have a 3D model ({cleared} missing files unlinked).")


@app.cli.command("export-cute")
@click.option("--out", "out_dir", type=click.Path(file_okay=False),
              help="Output folder (default: MODELS_DIR/stylized)")
@click.option("--detail", type=click.Choice(list(DETAIL_LEVELS)), default=DEFAULT_DETAIL,
              show_default=True, help="Polygon density (see DETAIL_LEVELS in stylize.py)")
@click.option("--ground/--no-ground", default=True, show_default=True,
              help="Add the grass tile with flowers")
def export_cute_command(out_dir, detail, ground):
    """Write a cute low-poly .glb for every tree to disk."""
    out_dir = out_dir or os.path.join(app.config["MODELS_DIR"], "stylized")
    os.makedirs(out_dir, exist_ok=True)
    count = 0
    for tree in Tree.query.order_by(Tree.id):
        name = f"{tree.tree_code or f'tree_{tree.id}'}_cute.glb"
        with open(os.path.join(out_dir, name), "wb") as f:
            f.write(build_stylized_glb(tree, detail, ground))
        count += 1
    print(f"Wrote {count} cute models ({detail} detail) to {out_dir}")


if not os.path.exists("data/stylized"):
    export_cute_command()


@app.cli.command("make-admin")
@click.argument("username")
def make_admin_command(username):
    """Give a user admin rights, creating the user (with a password prompt) if needed."""
    user = User.query.filter_by(username=username).first()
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
