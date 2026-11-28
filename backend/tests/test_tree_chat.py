"""Tests for POST /trees/<id>/chat with the Claude client replaced by a stub."""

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
import tree_memory
from app import app
from auth import issue_token
from db import Message, Notification, Tree, TreeMemory, User, db


class FakeClient:
    """Records the request and answers like the Messages API."""

    def __init__(self, text="Servus! The sun feels lovely on my leaves.", stop_reason="end_turn"):
        self.calls = []
        self.text, self.stop_reason = text, stop_reason
        self.messages = SimpleNamespace(create=self.create)

    def create(self, **kwargs):
        self.calls.append(kwargs)
        return SimpleNamespace(
            stop_reason=self.stop_reason,
            content=[SimpleNamespace(type="thinking", thinking=""),
                     SimpleNamespace(type="text", text=self.text)])


class TreeChatTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            db.session.query(TreeMemory).delete()
            db.session.query(Notification).delete()
            db.session.query(Message).delete()
            db.session.query(Tree).delete()
            db.session.query(User).delete()
            tree = Tree(tree_code="chat-tree", type="Tilia cordata", height=14.2, dbh=0.42,
                        latitude=48.149, longitude=11.569)
            other = Tree(tree_code="other-tree", type="Acer platanoides")
            user = User(username="alice", password_hash="unused", adopted_tree=tree)
            db.session.add_all([user, tree, other])
            db.session.commit()
            self.tree_id, self.other_id, self.user_id = tree.id, other.id, user.id
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()
        self.fake = FakeClient()
        tree_chat._client = self.fake
        # Memory has its own tests (test_tree_memory.py)
        self.saved_remember = tree_memory.remember_later
        tree_memory.remember_later = lambda *args: None

    def tearDown(self):
        tree_chat._client = None
        tree_memory.remember_later = self.saved_remember

    def chat(self, messages, **extra):
        return self.client.post(f"/trees/{self.tree_id}/chat", headers=self.headers,
                                json={"messages": messages, **extra})

    def test_reply_in_character_with_tree_facts(self):
        res = self.chat([{"role": "user", "content": "Hi tree!"},
                         {"role": "tree", "content": "Hello there."},
                         {"role": "user", "content": "How tall are you?"}],
                        tree_name="Kathi", weather="0° · Overcast")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.json, {"reply": "Servus! The sun feels lovely on my leaves.",
                                    "refused": False})
        call = self.fake.calls[0]
        self.assertEqual([m["role"] for m in call["messages"]], ["user", "assistant", "user"])
        self.assertIn("You are Kathi", call["system"])
        self.assertIn("Tilia cordata", call["system"])
        self.assertIn("about 14 m", call["system"])
        self.assertIn("0° · Overcast", call["system"])
        self.assertEqual(call["model"], tree_chat.MODEL)

    def test_the_tree_remembers_what_you_told_it(self):
        with app.app_context():
            db.session.add(TreeMemory(tree_id=self.tree_id, user_id=self.user_id,
                                      summary="job lost", mood="negative"))
            db.session.commit()
        self.chat([{"role": "user", "content": "Hi again"}])
        system = self.fake.calls[0]["system"]
        self.assertIn('Something this person told you today: "job lost" (negative)', system)

    def test_no_memory_from_another_tree_or_when_too_old(self):
        with app.app_context():
            db.session.add(TreeMemory(tree_id=self.other_id, user_id=self.user_id,
                                      summary="new job", mood="positive"))
            db.session.commit()
        self.chat([{"role": "user", "content": "Hi"}])
        self.assertNotIn("new job", self.fake.calls[-1]["system"])
        with app.app_context():
            memory = TreeMemory.query.one()
            memory.tree_id = self.tree_id
            memory.created_at = datetime.utcnow() - timedelta(days=tree_chat.MEMORY_DAYS + 1)
            db.session.commit()
        self.chat([{"role": "user", "content": "Hi"}])
        self.assertNotIn("Something this person told you", self.fake.calls[-1]["system"])

    def test_refusal_gets_an_in_character_reply(self):
        tree_chat._client = FakeClient(text="", stop_reason="refusal")
        res = self.chat([{"role": "user", "content": "Something bad"}])
        self.assertEqual(res.status_code, 200)
        self.assertTrue(res.json["refused"])
        self.assertEqual(res.json["reply"], tree_chat.REFUSAL_REPLY)

    def test_long_tree_reply_does_not_block_the_chat(self):
        res = self.chat([{"role": "user", "content": "Tell me everything"},
                         {"role": "tree", "content": "Leaves! " * 400},
                         {"role": "user", "content": "Wow"}])
        self.assertEqual(res.status_code, 200)
        sent = self.fake.calls[0]["messages"][1]["content"]
        self.assertEqual(len(sent), tree_chat.MAX_TREE_CHARS)

    def test_bad_requests(self):
        self.assertEqual(self.chat([]).status_code, 400)
        self.assertEqual(self.chat([{"role": "tree", "content": "Hi"}]).status_code, 400)
        self.assertEqual(self.chat([{"role": "user", "content": "x" * 501}]).status_code, 400)
        self.assertEqual(self.chat([{"role": "admin", "content": "Hi"}]).status_code, 400)
        res = self.client.post("/trees/999999/chat", headers=self.headers,
                               json={"messages": [{"role": "user", "content": "Hi"}]})
        self.assertEqual(res.status_code, 404)
        self.assertEqual(self.fake.calls, [])

    def test_only_the_adopted_tree_talks(self):
        res = self.client.post(f"/trees/{self.other_id}/chat", headers=self.headers,
                               json={"messages": [{"role": "user", "content": "Hi"}]})
        self.assertEqual(res.status_code, 403)
        self.assertEqual(self.fake.calls, [])

    def test_needs_login(self):
        res = self.client.post(f"/trees/{self.tree_id}/chat",
                               json={"messages": [{"role": "user", "content": "Hi"}]})
        self.assertEqual(res.status_code, 401)


class ApiKeyTests(unittest.TestCase):
    def setUp(self):
        self.saved = (tree_chat.KEY_FILE, os.environ.pop("ANTHROPIC_API_KEY", None))
        self.dir = tempfile.TemporaryDirectory()
        tree_chat.KEY_FILE = Path(self.dir.name) / ".key"

    def tearDown(self):
        tree_chat.KEY_FILE, env = self.saved
        if env is not None:
            os.environ["ANTHROPIC_API_KEY"] = env
        self.dir.cleanup()

    def test_reads_the_key_file(self):
        tree_chat.KEY_FILE.write_text("sk-ant-test\n")
        self.assertEqual(tree_chat._api_key(), "sk-ant-test")

    def test_environment_wins_over_the_file(self):
        tree_chat.KEY_FILE.write_text("sk-ant-file")
        os.environ["ANTHROPIC_API_KEY"] = "sk-ant-env"
        try:
            self.assertIsNone(tree_chat._api_key())  # the SDK reads the variable
        finally:
            del os.environ["ANTHROPIC_API_KEY"]

    def test_no_key_anywhere(self):
        self.assertIsNone(tree_chat._api_key())


if __name__ == "__main__":
    unittest.main()
