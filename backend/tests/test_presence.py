"""Messages, notes and gifts only work while you stand at the tree (presence.py)."""

import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import (Claim, Gift, Message, NoteNotification, NoteRead, Notification, Tree,
                TreeMemory, User, db)

AT_TREE = {"lat": 48.1500, "lon": 11.5700}
CLOSE = {"lat": 48.1503, "lon": 11.5700}  # about 33 m away
FAR = {"lat": 48.1520, "lon": 11.5700}  # about 220 m away


class PresenceTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (Claim, NoteRead, NoteNotification, Gift, TreeMemory, Notification,
                          Message, User, Tree):
                db.session.query(model).delete()
            tree = Tree(tree_code="presence-tree", latitude=48.15, longitude=11.57)
            db.session.add(tree)
            db.session.flush()
            users = [User(username=name, password_hash="unused", adopted_tree_id=tree.id)
                     for name in ("alice", "bob")]
            db.session.add_all(users)
            db.session.commit()
            self.tree_id = tree.id
            self.ids = {u.username: u.id for u in users}
            self.tokens = {u.username: issue_token(u) for u in users}
        self.client = app.test_client()

    def post(self, path, name, **body):
        return self.client.post(path, json=body,
                                headers={"Authorization": "Bearer " + self.tokens[name]})

    def get(self, path, name, **query):
        return self.client.get(path, query_string=query,
                               headers={"Authorization": "Bearer " + self.tokens[name]})

    def test_messages_are_left_and_read_at_the_tree(self):
        url = f"/trees/{self.tree_id}/messages"
        hello = {"content": "Hello", "recipient_id": self.ids["bob"]}
        for where in ({}, FAR):
            response = self.post(url, "alice", **hello, **where)
            self.assertEqual(response.status_code, 403)
            self.assertIn("Walk to the tree", response.json["message"]
                          if response.is_json else response.get_data(as_text=True))
        message = self.post(url, "alice", **hello, **CLOSE)
        self.assertEqual(message.status_code, 201)

        # Away from the tree, bob sees that it waits for him, not what it says
        away = self.get(url, "bob", **FAR).json
        self.assertEqual((away[0]["content"], away[0]["locked"]), (None, True))
        self.assertIsNone(self.get(url, "bob").json[0]["content"])
        here = self.get(url, "bob", **AT_TREE).json
        self.assertEqual(here[0]["content"], "Hello")
        self.assertNotIn("locked", here[0])
        # alice still sees what she wrote, anywhere
        self.assertEqual(self.get(url, "alice", **FAR).json[0]["content"], "Hello")

        read = f"/messages/{message.json['id']}/read"
        self.assertEqual(self.post(read, "bob", **FAR).status_code, 403)
        self.assertEqual(self.post(read, "bob", **AT_TREE).status_code, 204)

    def test_gifts_are_hung_read_and_taken_at_the_tree(self):
        url = f"/trees/{self.tree_id}/gifts"
        note = {"tier": "words", "note": "Hi neighbours"}
        self.assertEqual(self.post(url, "alice", **note, **FAR).status_code, 403)
        words = self.post(url, "alice", **note, **AT_TREE)
        self.assertEqual(words.status_code, 201)
        read = f"/gifts/{words.json['id']}/read"
        self.assertEqual(self.post(read, "bob", **FAR).status_code, 403)
        self.assertEqual(self.post(read, "bob", **CLOSE).json["note"], "Hi neighbours")

        thing = self.post(url, "alice", tier="thing", note="For you", item="brezn",
                          shop_id="s1", **AT_TREE)
        self.assertEqual(thing.status_code, 201)
        claim = f"/gifts/{thing.json['id']}/claim"
        self.assertEqual(self.post(claim, "bob").status_code, 403)
        self.assertEqual(self.post(claim, "bob", **FAR).status_code, 403)
        self.assertEqual(self.post(claim, "bob", **AT_TREE).status_code, 201)

    def test_bad_positions_count_as_away(self):
        url = f"/trees/{self.tree_id}/gifts"
        for where in ({"lat": "x", "lon": 11.57}, {"lat": 91, "lon": 11.57},
                      {"lat": 48.15}, {"lat": float("nan"), "lon": 11.57}):
            self.assertEqual(self.post(url, "alice", tier="words", note="Hi", **where).status_code,
                             403, where)


if __name__ == "__main__":
    unittest.main()
