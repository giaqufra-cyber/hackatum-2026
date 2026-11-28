import os

from flask import Flask, abort, request

import auth
from auth import current_user, login_required
from db import Tree, create_tree, db, trees_within

app = Flask(__name__)
app.config["SQLALCHEMY_DATABASE_URI"] = os.environ.get(
    "DATABASE_URL", "sqlite:///" + os.path.join(app.root_path, "trees.db")
)
# Signs auth tokens. Set a real random value via env outside local development.
app.config["SECRET_KEY"] = os.environ.get("SECRET_KEY", "dev-only-insecure-key")
db.init_app(app)
app.register_blueprint(auth.bp)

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

    return [t.to_dict() for t in query.all()]


@app.get("/trees/<int:tree_id>")
def get_tree(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    return tree.to_dict(include_branches=True)


@app.post("/trees")
@login_required
def add_tree():
    data = request.get_json()
    if not data or "type" not in data:
        abort(400, "JSON body with a 'type' field is required")
    return create_tree(data, owner=current_user()).to_dict(include_branches=True), 201


@app.delete("/trees/<int:tree_id>")
@login_required
def delete_tree(tree_id):
    tree = db.session.get(Tree, tree_id) or abort(404)
    if tree.owner_id != current_user().id:
        abort(403, "You can only delete your own trees")
    db.session.delete(tree)
    db.session.commit()
    return "", 204


@app.cli.command("seed")
def seed():
    """Insert a small example tree."""
    create_tree({
        "type": "oak",
        "latitude": 48.2625,
        "longitude": 11.6681,
        "height": 6.0,
        "branches": [{
            "start": [0, 0, 0], "end": [0, 0, 3], "radius": 0.3,
            "children": [
                {"start": [0, 0, 3], "end": [1.5, 0, 4.5], "radius": 0.12},
                {"start": [0, 0, 3], "end": [-1.2, 0.8, 4.8], "radius": 0.1,
                 "children": [{"start": [-1.2, 0.8, 4.8], "end": [-1.6, 1.4, 5.6], "radius": 0.04}]},
                {"start": [0, 0, 3], "end": [0, 0, 6], "radius": 0.15},
            ],
        }],
    })
    print("Seeded example tree.")


if __name__ == "__main__":
    app.run(debug=True, port=5000)
