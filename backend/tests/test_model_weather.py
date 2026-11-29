"""Tests for the weather options of GET /trees/<id>/model."""

import json
import os
import struct
import tempfile
import unittest
from pathlib import Path

# app initializes its database at import time.
_tmp = tempfile.TemporaryDirectory()
os.environ.setdefault("DATABASE_URL", "sqlite:///" + str(Path(_tmp.name) / "test.db"))

from app import app
from auth import issue_token
from db import Message, Tree, User, db
from scripts.stylize import MODEL_MODES
from weather_scene import KINDS


def gltf_json(glb):
    length = struct.unpack("<I", glb[12:16])[0]
    return json.loads(glb[20:20 + length])


class ModelWeatherTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            db.session.query(Message).delete()
            db.session.query(Tree).delete()
            db.session.query(User).delete()
            user = User(username="alice", password_hash="unused")
            tree = Tree(tree_code="weather-tree", type="Tilia cordata", height=12.0)
            db.session.add_all([user, tree])
            db.session.commit()
            self.tree_id = tree.id
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()

    def model(self, query=""):
        return self.client.get(f"/trees/{self.tree_id}/model{query}", headers=self.headers)

    def test_without_weather_only_the_tree(self):
        gltf = gltf_json(self.model("?detail=low&birds=false").data)
        self.assertEqual([n["name"] for n in gltf["nodes"]], ["tree"])
        self.assertNotIn("animations", gltf)

    def test_every_weather_kind_adds_an_animated_sky(self):
        for kind in KINDS:
            for night in ("false", "true"):
                res = self.model(f"?detail=low&weather={kind}&night={night}")
                self.assertEqual(res.status_code, 200, kind)
                gltf = gltf_json(res.data)
                self.assertGreater(len(gltf["nodes"]), 1, kind)
                self.assertEqual(len(gltf["animations"]), 1, kind)

    def test_rain_falls_in_sheets(self):
        gltf = gltf_json(self.model("?detail=low&weather=rain").data)
        names = [n["name"] for n in gltf["nodes"]]
        self.assertIn("clouds", names)
        self.assertEqual(sum(n.startswith("rain_") for n in names), 6)

    def test_every_season_with_weather_envelopes_and_gifts(self):
        # The app's season preview sends a mode along with everything else
        for mode in MODEL_MODES:
            res = self.model(f"?detail=low&mode={mode}&weather=snow&envelopes=2&gifts=brezn,beer")
            self.assertEqual(res.status_code, 200, mode)
            self.assertEqual(res.headers["X-Tree-Mode"], mode)
            names = [n["name"] for n in gltf_json(res.data)["nodes"]]
            self.assertIn("envelopes", names, mode)
            self.assertEqual(sum(n.startswith("gift_") for n in names), 2, mode)

    def test_times_of_day(self):
        def sky(query):
            nodes = gltf_json(self.model(f"?detail=low&weather=clear{query}").data)["nodes"]
            return {n["name"]: n.get("translation") for n in nodes if n["name"] != "tree"}
        day, morning, evening = sky(""), sky("&time=morning"), sky("&time=evening")
        self.assertLess(morning["sun"][1], day["sun"][1])  # low…
        self.assertLess(morning["sun"][0], 0)  # …in the east (left)
        self.assertGreater(evening["sun"][0], 0)  # …or the west (right)
        self.assertIn("night_sky", sky("&time=night"))
        self.assertEqual(sky("&night=true").keys(), sky("&time=night").keys())

    def test_bad_weather_parameters(self):
        self.assertEqual(self.model("?weather=clear&time=noon").status_code, 400)
        self.assertEqual(self.model("?weather=hail").status_code, 400)
        self.assertEqual(self.model("?weather=rain&intensity=lots").status_code, 400)


if __name__ == "__main__":
    unittest.main()
