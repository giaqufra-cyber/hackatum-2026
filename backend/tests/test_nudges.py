"""The tree suggests writing to a neighbour about what they told it (nudges)."""

import unittest
from datetime import datetime, timedelta

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Message, Notification, NudgeResponse, Tree, TreeMemory, User, db


class NudgeTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (NudgeResponse, TreeMemory, Notification, Message, Tree, User):
                db.session.query(model).delete()
            tree, other = Tree(tree_code="nudge-tree"), Tree(tree_code="other-tree")
            users = {n: User(username=n, password_hash="unused", adopted_tree=tree)
                     for n in ("alice", "bob", "carol")}
            users["dave"] = User(username="dave", password_hash="unused", adopted_tree=other)
            db.session.add_all([tree, other, *users.values()])
            db.session.commit()
            self.tree_id, self.other_id = tree.id, other.id
            self.ids = {n: u.id for n, u in users.items()}
            self.tokens = {n: issue_token(u) for n, u in users.items()}
        self.client = app.test_client()

    def remember(self, name, summary, mood, hours_ago=1, tree="tree"):
        with app.app_context():
            memory = TreeMemory(tree_id=self.tree_id if tree == "tree" else self.other_id,
                                user_id=self.ids[name], summary=summary, mood=mood,
                                created_at=datetime.utcnow() - timedelta(hours=hours_ago))
            db.session.add(memory)
            db.session.commit()
            return memory.id

    def nudges(self, name):
        res = self.client.get(f"/trees/{self.tree_id}/nudges",
                              headers={"Authorization": "Bearer " + self.tokens[name]})
        return res.json if res.status_code == 200 else res.status_code

    def test_neighbours_are_nudged_for_a_day(self):
        self.remember("alice", "job lost", "negative", hours_ago=2)
        self.remember("carol", "passed exam", "positive", hours_ago=30)  # too long ago
        self.remember("dave", "new baby", "positive", tree="other")  # another tree
        bobs = self.nudges("bob")
        self.assertEqual([(n["username"], n["summary"], n["mood"]) for n in bobs],
                         [("alice", "job lost", "negative")])
        self.assertEqual(bobs[0]["user_id"], self.ids["alice"])
        self.assertIn("profile_picture_path", bobs[0])
        self.assertEqual(self.nudges("alice"), [])  # not about yourself
        self.assertEqual(self.nudges("dave"), 403)  # not his tree

    def test_writing_to_them_or_not_now_ends_it(self):
        memory = self.remember("alice", "job lost", "negative")
        sent = self.client.post(f"/trees/{self.tree_id}/messages",
                                json={"content": "So sorry, want to grab a coffee?",
                                      "recipient_id": self.ids["alice"]},
                                headers={"Authorization": "Bearer " + self.tokens["bob"]})
        self.assertEqual(sent.status_code, 201)
        self.assertEqual(self.nudges("bob"), [])
        self.assertEqual(len(self.nudges("carol")), 1)  # carol hasn't answered yet
        res = self.client.post(f"/nudges/{memory}/dismiss",
                               headers={"Authorization": "Bearer " + self.tokens["carol"]})
        self.assertEqual(res.status_code, 204)
        self.assertEqual(self.nudges("carol"), [])
        with app.app_context():
            self.assertEqual(sorted((r.user_id, r.action) for r in NudgeResponse.query),
                             sorted([(self.ids["bob"], "sent"), (self.ids["carol"], "dismissed")]))

    def test_something_new_is_suggested_again(self):
        old = self.remember("alice", "bad day", "negative", hours_ago=5)
        self.client.post(f"/nudges/{old}/dismiss",
                         headers={"Authorization": "Bearer " + self.tokens["bob"]})
        with app.app_context():  # the classifier replaces her memory
            db.session.delete(db.session.get(TreeMemory, old))
            db.session.commit()
        self.remember("alice", "got the job", "positive")
        self.assertEqual([n["summary"] for n in self.nudges("bob")], ["got the job"])

    def test_memories_stay_with_the_tree_they_were_told_to(self):
        # alice told another tree (before she adopted this one)
        self.remember("alice", "job lost", "negative", tree="other")
        self.assertEqual(self.nudges("bob"), [])

    def test_every_other_adopter_is_nudged(self):
        self.remember("alice", "job lost", "negative")
        self.remember("bob", "passed exam", "positive")
        self.assertEqual([n["username"] for n in self.nudges("carol")], ["bob", "alice"])
        self.assertEqual([n["username"] for n in self.nudges("bob")], ["alice"])
        self.assertEqual([n["username"] for n in self.nudges("alice")], ["bob"])

    def test_the_tree_knows_in_the_chat(self):
        import tree_chat
        from tree_memory import nudges_for
        self.remember("alice", "job lost", "negative")
        with app.app_context():
            bob = db.session.get(User, self.ids["bob"])
            tree = db.session.get(Tree, self.tree_id)
            prompt = tree_chat.persona(tree, "Stina", None, None, nudges_for(bob, self.tree_id))
            self.assertIn('alice: "job lost" (negative)', prompt)
            alice = db.session.get(User, self.ids["alice"])
            self.assertNotIn("Neighbours", tree_chat.persona(
                tree, "Stina", None, None, nudges_for(alice, self.tree_id)))

    def test_someone_who_left_the_tree_is_not_suggested(self):
        self.remember("alice", "job lost", "negative")
        with app.app_context():
            db.session.get(User, self.ids["alice"]).adopted_tree_id = None
            db.session.commit()
        self.assertEqual(self.nudges("bob"), [])


if __name__ == "__main__":
    unittest.main()
