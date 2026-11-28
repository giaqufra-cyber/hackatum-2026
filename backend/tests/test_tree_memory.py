"""Tests for the tree's memory of chats, with the Claude client replaced by a stub."""

import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from types import SimpleNamespace

# app initializes its database at import time.
_tmp = tempfile.TemporaryDirectory()
os.environ.setdefault("DATABASE_URL", "sqlite:///" + str(Path(_tmp.name) / "test.db"))

import tree_chat
from app import app
from auth import issue_token
from db import Message, Notification, NudgeResponse, Tree, TreeMemory, User, db


def text_response(text, stop_reason="end_turn"):
    return SimpleNamespace(stop_reason=stop_reason,
                           content=[SimpleNamespace(type="text", text=text)])


class FakeClient:
    """Chat calls get a reply; classifier calls (with an output format) get `verdict`."""

    def __init__(self, verdict=None, fail=False):
        self.calls = []
        self.verdict = verdict or {"save": False, "summary": "", "mood": "negative"}
        self.fail = fail
        self.messages = SimpleNamespace(create=self.create)

    def create(self, **kwargs):
        self.calls.append(kwargs)
        if "format" in kwargs.get("output_config", {}):
            if self.fail:
                raise RuntimeError("classifier down")
            return text_response(json.dumps(self.verdict))
        return text_response("Oh no, I'm sorry. My branches are here for you.")


class TreeMemoryTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        app.config["TREE_MEMORY_SYNC"] = True
        with app.app_context():
            for model in (NudgeResponse, TreeMemory, Notification, Message, Tree, User):
                db.session.query(model).delete()
            tree = Tree(tree_code="memory-tree", type="Tilia cordata")
            alice = User(username="alice", password_hash="unused", adopted_tree=tree)
            bob = User(username="bob", password_hash="unused", adopted_tree=tree)
            eve = User(username="eve", password_hash="unused")
            db.session.add_all([tree, alice, bob, eve])
            db.session.commit()
            self.tree_id, self.alice_id, self.bob_id = tree.id, alice.id, bob.id
            self.tokens = {u.username: issue_token(u) for u in (alice, bob, eve)}
        self.client = app.test_client()

    def tearDown(self):
        tree_chat._client = None
        app.config.pop("TREE_MEMORY_SYNC", None)

    def chat(self, text, fake, user="alice"):
        tree_chat._client = fake
        return self.client.post(f"/trees/{self.tree_id}/chat",
                                headers={"Authorization": "Bearer " + self.tokens[user]},
                                json={"messages": [{"role": "user", "content": text}]})

    def memories(self, user="bob"):
        return self.client.get(f"/trees/{self.tree_id}/memories",
                               headers={"Authorization": "Bearer " + self.tokens[user]})

    def test_strong_emotion_is_remembered(self):
        fake = FakeClient({"save": True, "summary": "  Job   LOST ", "mood": "negative"})
        res = self.chat("Shitty day, I lost my job :(", fake)
        self.assertEqual(res.status_code, 200)
        with app.app_context():
            memory = TreeMemory.query.one()
            self.assertEqual((memory.summary, memory.mood, memory.user_id),
                             ("job lost", "negative", self.alice_id))
        classify_call = fake.calls[1]
        self.assertIn("Person: Shitty day, I lost my job :(",
                      classify_call["messages"][0]["content"])

        listed = self.memories("bob").json  # another adopter of the tree
        self.assertEqual([(m["summary"], m["mood"], m["username"]) for m in listed],
                         [("job lost", "negative", "alice")])
        self.assertTrue(listed[0]["created_at"].endswith("Z"))

    def test_small_talk_is_not_stored(self):
        self.chat("What kind of tree are you?", FakeClient())
        with app.app_context():
            self.assertEqual(TreeMemory.query.count(), 0)

    def test_classifier_sees_what_is_already_known(self):
        with app.app_context():
            db.session.add(TreeMemory(tree_id=self.tree_id, user_id=self.alice_id,
                                      summary="job lost", mood="negative"))
            db.session.commit()
        fake = FakeClient()
        self.chat("Still sad about the job", fake)
        self.assertIn('"job lost"', fake.calls[1]["messages"][0]["content"])

    def test_one_memory_per_user_the_newest_wins(self):
        self.chat("I lost my job", FakeClient({"save": True, "summary": "job lost",
                                               "mood": "negative"}))
        self.chat("Still sad about it", FakeClient())  # same thing: not saved again
        self.chat("Guess what, I got a new job!", FakeClient(
            {"save": True, "summary": "new job", "mood": "positive"}))
        with app.app_context():
            self.assertEqual([(m.summary, m.mood) for m in TreeMemory.query],
                             [("new job", "positive")])

    def test_classifier_failure_does_not_break_the_chat(self):
        res = self.chat("I passed my exam!", FakeClient(fail=True))
        self.assertEqual(res.status_code, 200)
        with app.app_context():
            self.assertEqual(TreeMemory.query.count(), 0)

    def test_old_memories_are_pruned_and_hidden(self):
        now = datetime.utcnow()
        with app.app_context():
            db.session.add_all([
                TreeMemory(tree_id=self.tree_id, user_id=self.alice_id, summary="ancient news",
                           mood="positive", created_at=now - timedelta(days=40)),
                TreeMemory(tree_id=self.tree_id, user_id=self.bob_id, summary="last month",
                           mood="positive", created_at=now - timedelta(days=20)),
            ])
            db.session.commit()
        self.assertEqual(self.memories().json, [])  # older than RECENT_DAYS
        self.chat("Hello!", FakeClient())  # writing prunes past RETENTION_DAYS
        with app.app_context():
            self.assertEqual([m.summary for m in TreeMemory.query], ["last month"])

    def test_only_the_community_can_read(self):
        self.assertEqual(self.memories("eve").status_code, 403)
        self.assertEqual(self.memories("bob").status_code, 200)


if __name__ == "__main__":
    unittest.main()
