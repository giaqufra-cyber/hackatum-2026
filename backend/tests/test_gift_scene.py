"""Low-poly gifts hanging from the crown (GET /trees/<id>/model?gifts=…)."""

import json
import math
import struct
import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Claim, Gift, Message, Notification, Tree, TreeMemory, User, db
from gift_scene import ITEMS, MAX_GIFTS, _Crown, gift_nodes


def gltf(glb):
    length = struct.unpack("<I", glb[12:16])[0]
    return json.loads(glb[20:20 + length])


class GiftSceneTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (Claim, Gift, TreeMemory, Notification, Message, Tree, User):
                db.session.query(model).delete()
            user = User(username="alice", password_hash="unused")
            tree = Tree(tree_code="gift-tree", type="Tilia cordata", height=12.0)
            db.session.add_all([user, tree])
            db.session.commit()
            self.tree_id = tree.id
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()

    def model(self, query):
        return self.client.get(f"/trees/{self.tree_id}/model?detail=low&mode=summer{query}",
                               headers=self.headers)

    def test_gifts_hang_and_swing(self):
        g = gltf(self.model("&gifts=brezn,coffee,water,beer").data)
        gifts = [n["name"] for n in g["nodes"] if n["name"].startswith("gift_")]
        self.assertEqual(gifts, ["gift_0_brezn", "gift_1_coffee", "gift_2_water", "gift_3_beer"])
        swinging = {g["nodes"][c["target"]["node"]]["name"] for c in g["animations"][0]["channels"]
                    if c["target"]["path"] == "rotation"}
        self.assertTrue(set(gifts) <= swinging)
        # Together with weather and envelopes
        names = {n["name"] for n in gltf(self.model("&gifts=beer&envelopes=1&weather=rain").data)["nodes"]}
        self.assertTrue({"gift_0_beer", "envelopes", "clouds"} <= names)

    def test_bad_gifts(self):
        for value in ("cake", "beer,,cake", ",".join(["beer"] * (MAX_GIFTS + 1))):
            self.assertEqual(self.model(f"&gifts={value}").status_code, 400, value)
        self.assertEqual(self.model("&gifts=").status_code, 200)

    def test_tied_inside_the_crown_hanging_clear_of_it(self):
        d = {"height": 12.0, "base": 3.0, "crown_h": 9.0, "crown_r": 3.0, "trunk_r": 0.3}
        low = dict(d, base=1.2, crown_h=10.8)  # a crown down to the grass
        leafy = [((0.0, 7.0, 0.0), (3.0, 3.5, 3.0), True),
                 ((1.8, 4.5, 0.8), (1.6, 1.4, 1.6), False),
                 ((-1.6, 4.8, -0.9), (1.5, 1.5, 1.5), False)]
        low_leafy = [((0.0, 3.0, 0.0), (2.6, 2.2, 2.6), False), *leafy]
        items = list(ITEMS) + ["brezn", "beer"]
        for name, dims, clumps in (("leafy", d, leafy), ("low leafy", low, low_leafy),
                                   ("conifer", d, []), ("low conifer", low, [])):
            crown = _Crown(dims, clumps, bare=False)
            for node in gift_nodes(dims, items, clumps):
                hook = node["translation"]
                self.assertTrue(crown.inside(hook), (name, node["name"]))  # not in mid-air
                points = [tuple(h + c for h, c in zip(hook, p))
                          for tris, part, _ in node["parts"] if part != "string"
                          for t in tris for p in t]
                self.assertGreater(min(p[1] for p in points), 0, name)  # above the grass
                self.assertLess(max(p[1] for p in points), hook[1], name)  # hangs down
                inside = [p for p in points if crown.inside(p, margin=0.9)]
                self.assertEqual(inside, [], (name, node["name"]))  # clear of the leaves

    def test_bare_winter_branches(self):
        d = {"height": 12.0, "base": 3.0, "crown_h": 9.0, "crown_r": 3.0, "trunk_r": 0.3}
        clumps = [((2.0, 6.0, 1.0), (1.5, 1.5, 1.5), True),
                  ((-2.0, 6.5, -0.5), (1.5, 1.5, 1.5), True)]
        nodes = gift_nodes(d, ["brezn", "beer"], clumps, bare=True)
        for node in nodes:
            hook = node["translation"]
            self.assertGreater(math.hypot(hook[0], hook[2]), d["trunk_r"])  # out on a limb


if __name__ == "__main__":
    unittest.main()
