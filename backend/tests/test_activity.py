"""GET /trees counts what happened at each tree (`activity`), for the map."""

import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Claim, Gift, Message, Notification, Tree, TreeMemory, User, db


class ActivityTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (Claim, Gift, TreeMemory, Notification, Message, User, Tree):
                db.session.query(model).delete()
            busy = Tree(tree_code="busy", latitude=48.15, longitude=11.57)
            quiet = Tree(tree_code="quiet", latitude=48.151, longitude=11.57)
            db.session.add_all([busy, quiet])
            db.session.flush()
            alice = User(username="Alice", password_hash="x", adopted_tree_id=busy.id)
            bob = User(username="Bob", password_hash="x", adopted_tree_id=busy.id)
            db.session.add_all([alice, bob])
            db.session.flush()
            db.session.add_all([
                Gift(tree=busy, author=alice, tier="words", note="Hi"),
                Gift(tree=busy, author=bob, tier="thing", note="For you", item="brezn",
                     shop_id="s1", price_cents=150),
                Message(tree=busy, author=alice, recipient=bob, content="Hello"),
            ])
            db.session.commit()
            self.ids = (busy.id, quiet.id)
            self.headers = {"Authorization": "Bearer " + issue_token(alice)}
        self.client = app.test_client()

    def test_gifts_and_messages_count(self):
        trees = {t["id"]: t for t in self.client.get(
            "/trees?south=48.1&west=11.5&north=48.2&east=11.6", headers=self.headers).json}
        busy, quiet = self.ids
        self.assertEqual(trees[busy]["activity"], 3)
        self.assertEqual(trees[quiet]["activity"], 0)
        self.assertEqual(self.client.get(f"/trees/{busy}", headers=self.headers).json["activity"], 3)


if __name__ == "__main__":
    unittest.main()
