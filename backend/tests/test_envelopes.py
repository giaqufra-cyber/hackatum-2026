"""Envelopes on the trunk for unread messages (GET /trees/<id>/model?envelopes=…)."""

import json
import struct
import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Claim, Gift, Message, Notification, Tree, TreeMemory, User, db
from envelopes import envelope_nodes


def gltf(glb):
    length = struct.unpack("<I", glb[12:16])[0]
    return json.loads(glb[20:20 + length])


class EnvelopeTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (Claim, Gift, TreeMemory, Notification, Message, Tree, User):
                db.session.query(model).delete()
            user = User(username="alice", password_hash="unused")
            tree = Tree(tree_code="envelope-tree", type="Tilia cordata", height=12.0)
            db.session.add_all([user, tree])
            db.session.commit()
            self.tree_id = tree.id
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()

    def model(self, query):
        return self.client.get(f"/trees/{self.tree_id}/model?detail=low&mode=summer{query}",
                               headers=self.headers)

    def test_envelopes_are_added_to_the_model(self):
        names = [n["name"] for n in gltf(self.model("").data)["nodes"]]
        self.assertNotIn("envelopes", names)
        for count in (1, 2, 3):
            names = [n["name"] for n in gltf(self.model(f"&envelopes={count}").data)["nodes"]]
            self.assertIn("envelopes", names)
        # Together with the weather
        names = [n["name"] for n in gltf(self.model("&envelopes=2&weather=rain").data)["nodes"]]
        self.assertTrue({"envelopes", "clouds"} <= set(names))

    def test_unchanged_models_are_not_sent_again(self):
        first = self.model("&envelopes=1")
        etag = first.headers["ETag"]
        again = self.client.get(f"/trees/{self.tree_id}/model?detail=low&mode=summer&envelopes=1",
                                headers={**self.headers, "If-None-Match": etag})
        self.assertEqual((again.status_code, again.data), (304, b""))
        changed = self.client.get(f"/trees/{self.tree_id}/model?detail=low&mode=summer&envelopes=2",
                                  headers={**self.headers, "If-None-Match": etag})
        self.assertEqual(changed.status_code, 200)
        self.assertNotEqual(changed.headers["ETag"], etag)

    def test_bad_counts(self):
        for value in ("4", "-1", "many", "1.5"):
            self.assertEqual(self.model(f"&envelopes={value}").status_code, 400, value)

    def test_stacked_on_the_bare_trunk_without_overlapping(self):
        d = {"height": 12.0, "base": 3.0, "crown_h": 9.0, "crown_r": 3.0, "trunk_r": 0.3}
        for count in (1, 2, 3):
            parts = dict((name, tris) for tris, name, _ in envelope_nodes(d, count)[0]["parts"])
            front = parts["paper"]  # two triangles per envelope
            self.assertEqual(len(front), 2 * count)
            spans = sorted((min(p[1] for t in front[i:i + 2] for p in t),
                            max(p[1] for t in front[i:i + 2] for p in t))
                           for i in range(0, len(front), 2))
            self.assertGreaterEqual(spans[0][0], 0)  # above the ground
            self.assertLessEqual(spans[-1][1], d["base"])  # below the crown
            for (_, top), (bottom, _) in zip(spans, spans[1:]):
                self.assertLess(top, bottom)  # each in its own slice

    def test_personal_messages_are_red_and_in_front(self):
        d = {"height": 12.0, "base": 3.0, "crown_h": 9.0, "crown_r": 3.0, "trunk_r": 0.3}
        parts = dict((name, tris) for tris, name, _ in envelope_nodes(d, 2, personal=1)[0]["parts"])
        self.assertEqual(len(parts["red_paper"]), 2)  # one red envelope
        self.assertEqual(len(parts["paper"]), 4)  # two cream ones
        self.assertTrue({"red_paper_shade", "red_flap", "red_seal"} <= set(parts))
        # "ONLY FOR YOU" written on the red one, below its seal, on its front
        text = [p for t in parts["red_text"] for p in t]
        self.assertGreater(len(parts["red_text"]), 40)
        red = [p for t in parts["red_paper"] for p in t]
        self.assertGreaterEqual(min(p[1] for p in text), min(p[1] for p in red))
        self.assertLess(max(p[1] for p in text), max(p[1] for p in red))
        self.assertGreater(min(p[2] for p in text), max(p[2] for p in red))  # in front
        cream = dict((name, tris) for tris, name, _ in envelope_nodes(d, 3)[0]["parts"])
        self.assertNotIn("red_text", cream)  # only personal ones say it
        # The red one takes the first spot: low on the trunk, facing the camera
        lowest = lambda tris: min(p[1] for t in tris for p in t)
        self.assertLess(lowest(parts["red_paper"]), lowest(parts["paper"]))
        with self.assertRaises(ValueError):
            envelope_nodes(d, 2, personal=2)  # more than fit on the trunk
        # Through the API
        names = [n["name"] for n in gltf(self.model("&envelopes=1&personal=2").data)["nodes"]]
        self.assertIn("envelopes", names)
        for query in ("&personal=4", "&personal=-1", "&envelopes=2&personal=2", "&personal=x"):
            self.assertEqual(self.model(query).status_code, 400, query)

    def test_no_envelopes(self):
        self.assertEqual(envelope_nodes({"height": 10, "base": 2, "crown_h": 8,
                                         "crown_r": 2, "trunk_r": 0.2}, 0)[0]["parts"], [])


if __name__ == "__main__":
    unittest.main()
