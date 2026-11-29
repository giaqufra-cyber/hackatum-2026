"""Songbirds visiting the tree model (GET /trees/<id>/model?birds=…)."""

import json
import math
import random
import struct
import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from birds import bird_nodes
from db import Claim, Gift, Message, Notification, Tree, TreeMemory, User, db
from weather_scene import LOOP_S


def gltf(glb):
    length = struct.unpack("<I", glb[12:16])[0]
    return json.loads(glb[20:20 + length])


class BirdTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (Claim, Gift, TreeMemory, Notification, Message, Tree, User):
                db.session.query(model).delete()
            user = User(username="alice", password_hash="unused")
            self.trees = [Tree(tree_code="lime", type="Tilia cordata", height=12.0),
                          Tree(tree_code="spruce", type="Picea abies", height=18.0)]
            db.session.add_all([user, *self.trees])
            db.session.commit()
            self.tree_ids = [tree.id for tree in self.trees]
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()

    def model(self, tree_id, query):
        response = self.client.get(f"/trees/{tree_id}/model?detail=low{query}", headers=self.headers)
        self.assertEqual(response.status_code, 200)
        return gltf(response.data)

    def birds(self, g):
        return [n for n in g["nodes"] if n["name"].startswith("bird_") and "_wing_" not in n["name"]]

    def test_birds_visit_and_fly_off_except_in_winter(self):
        for tree_id in self.tree_ids:  # a leafy crown and a conifer
            for mode in ("spring", "summer", "autumn", "easter", "oktoberfest"):
                g = self.model(tree_id, f"&mode={mode}")
                birds = self.birds(g)
                self.assertIn(len(birds), (1, 2), mode)
                for bird in birds:
                    index = g["nodes"].index(bird)
                    self.assertEqual(bird["scale"], [0, 0, 0])  # hidden until it comes
                    wings = [g["nodes"][c]["name"] for c in bird["children"]]
                    self.assertEqual(len(wings), 2)
                    paths = {c["target"]["path"] for c in g["animations"][0]["channels"]
                             if c["target"]["node"] == index}
                    self.assertEqual(paths, {"translation", "rotation", "scale"})
                # Every track loops with the rest of the animation
                for sampler in g["animations"][0]["samplers"]:
                    self.assertAlmostEqual(g["accessors"][sampler["input"]]["max"][0], LOOP_S, 3)
            for mode in ("winter", "christmas"):
                self.assertEqual(self.birds(self.model(tree_id, f"&mode={mode}")), [], mode)
        self.assertEqual(self.birds(self.model(self.tree_ids[0], "&mode=summer&birds=false")), [])

    def test_a_bird_sits_on_top_of_the_leaves(self):
        d = {"height": 12.0, "base": 3.0, "crown_h": 8.0, "crown_r": 3.5, "trunk_r": 0.3}
        clumps = [((0.0, 7.0, 0.0), (3.0, 2.5, 3.0), True), ((0.0, 10.5, 0.0), (1.5, 1.2, 1.5), True)]
        for seed in range(10):
            for bird in bird_nodes(d, clumps, random.Random(seed)):
                # Only the top clump is free above; the lower one has another on top
                self.assertTrue(math.isclose(bird["perch"][1], 10.5 + 0.86 * 1.2))
                # Sitting there between flying in and off
                translation = bird["animation"][0]
                seat = tuple(bird["translation"])
                self.assertIn(seat, [tuple(v) for v in translation["values"]])
                self.assertGreater(seat[1], bird["perch"][1])


if __name__ == "__main__":
    unittest.main()
