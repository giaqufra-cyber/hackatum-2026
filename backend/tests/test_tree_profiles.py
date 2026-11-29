"""The tree learns its neighbours' interests and now and then suggests an
activity for them (tree_profiles.py), with the Claude client replaced by a stub."""

import json
import unittest
from datetime import timedelta
from types import SimpleNamespace

from test_support import assert_test_database

import tree_chat
import tree_profiles
from app import app
from auth import issue_token
from db import (Message, Notification, NudgeResponse, Tree, TreeMemory, TreePost, TreePostRead,
                User, UserProfile, db)

AT_TREE = {"lat": 48.15, "lon": 11.57}
FAR = {"lat": 48.16, "lon": 11.57}


def text_response(text):
    return SimpleNamespace(stop_reason="end_turn",
                           content=[SimpleNamespace(type="text", text=text)])


class FakeClaude:
    """Answers the chat, the memory classifier, the profile and the suggestion."""

    def __init__(self, interests):
        self.interests = interests  # what the profile call returns next
        self.suggestions = 0
        self.messages = SimpleNamespace(create=self.create)

    def create(self, **kwargs):
        system = kwargs.get("system", "")
        if system == tree_profiles.PROFILE_PROMPT:
            return text_response(json.dumps({"interests": self.interests, "changed": True}))
        if system == tree_profiles.SUGGEST_PROMPT:
            self.suggestions += 1
            assert "board games" in kwargs["messages"][0]["content"]
            return text_response(json.dumps({
                "suggest": True, "activity": "a board game evening",
                "message": "I think some of you might enjoy a board game evening. "
                           "Maybe you could meet up on Friday under my branches?"}))
        if "format" in kwargs.get("output_config", {}):  # the memory classifier
            return text_response(json.dumps({"save": False, "summary": "", "mood": "positive"}))
        return text_response("How lovely!")


class TreeProfileTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        app.config["TREE_MEMORY_SYNC"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (TreePostRead, TreePost, UserProfile, NudgeResponse, TreeMemory,
                          Notification, Message, User, Tree):
                db.session.query(model).delete()
            tree = Tree(tree_code="profile-tree", latitude=48.15, longitude=11.57)
            db.session.add(tree)
            db.session.flush()
            users = [User(username=n, password_hash="x", adopted_tree_id=tree.id)
                     for n in ("Alice", "Bob")]
            db.session.add_all(users)
            db.session.commit()
            self.tree_id = tree.id
            self.tokens = {u.username: issue_token(u) for u in users}
        self.client = app.test_client()

    def tearDown(self):
        tree_chat._client = None
        app.config.pop("TREE_MEMORY_SYNC", None)

    def headers(self, name):
        return {"Authorization": "Bearer " + self.tokens[name]}

    def chat(self, name, text, fake):
        tree_chat._client = fake
        response = self.client.post(f"/trees/{self.tree_id}/chat", headers=self.headers(name),
                                    json={"messages": [{"role": "user", "content": text}]})
        self.assertEqual(response.status_code, 200)

    def test_learns_interests_then_suggests_once_in_a_while(self):
        fake = FakeClaude(["board games", "Cooking;  Italian food "])
        self.chat("Alice", "I love board games and cooking", fake)
        with app.app_context():
            profile = UserProfile.query.one()
            self.assertEqual(profile.interest_list, ["board games", "cooking, italian food"])
        # One person isn't enough to suggest anything
        self.assertEqual(fake.suggestions, 0)

        fake.interests = ["board games", "free on fridays"]
        self.chat("Bob", "Friday nights are for board games!", fake)
        self.assertEqual(fake.suggestions, 1)
        with app.app_context():
            post = TreePost.query.one()
            self.assertIn("some of you", post.content)
            self.assertNotIn("Alice", post.content)

        # Not again so soon, even with news
        fake.interests = ["board games", "chess"]
        self.chat("Alice", "Also chess", fake)
        self.assertEqual(fake.suggestions, 1)
        # …but after SUGGEST_EVERY_DAYS
        with app.app_context():
            post = TreePost.query.one()
            post.created_at -= timedelta(days=tree_profiles.SUGGEST_EVERY_DAYS + 1)
            db.session.commit()
        self.chat("Bob", "And I started running", fake)
        self.assertEqual(fake.suggestions, 2)

    def test_posts_are_read_at_the_tree(self):
        with app.app_context():
            db.session.add(TreePost(tree_id=self.tree_id, activity="a picnic",
                                    content="I think some of you might enjoy a picnic."))
            db.session.commit()
        url = f"/trees/{self.tree_id}/posts"
        away = self.client.get(url, query_string=FAR, headers=self.headers("Alice")).json
        self.assertEqual((away[0]["content"], away[0]["locked"], away[0]["read"]),
                         (None, True, False))
        here = self.client.get(url, query_string=AT_TREE, headers=self.headers("Alice")).json
        self.assertIn("picnic", here[0]["content"])

        read = f"/tree-posts/{here[0]['id']}/read"
        self.assertEqual(self.client.post(read, json=FAR, headers=self.headers("Alice")).status_code,
                         403)
        self.assertTrue(self.client.post(read, json=AT_TREE, headers=self.headers("Alice"))
                        .json["read"])
        # Read for Alice, still new for Bob
        self.assertFalse(self.client.get(url, query_string=AT_TREE,
                                         headers=self.headers("Bob")).json[0]["read"])


if __name__ == "__main__":
    unittest.main()
