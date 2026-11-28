"""Ids stay consistent: the database refuses references to trees or users
that don't exist, and deleting one cleans up what pointed at it."""

import unittest

from sqlalchemy.exc import IntegrityError

from test_support import assert_test_database

from app import app
from db import Message, Notification, NudgeResponse, Tree, TreeMemory, User, db


class IntegrityTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (NudgeResponse, TreeMemory, Notification, Message, Tree, User):
                db.session.query(model).delete()
            tree = Tree(tree_code="integrity-tree")
            alice = User(username="alice", password_hash="unused", adopted_tree=tree)
            db.session.add_all([tree, alice])
            db.session.flush()
            db.session.add(TreeMemory(tree_id=tree.id, user_id=alice.id,
                                      summary="job lost", mood="negative"))
            db.session.commit()
            self.tree_id, self.alice_id = tree.id, alice.id

    def test_a_reference_to_a_missing_tree_is_refused(self):
        with app.app_context():
            alice = db.session.get(User, self.alice_id)
            alice.adopted_tree_id = self.tree_id + 1000
            with self.assertRaises(IntegrityError):
                db.session.commit()
            db.session.rollback()

    def test_deleting_a_tree_or_user_leaves_nothing_dangling(self):
        with app.app_context():
            db.session.query(Tree).filter_by(id=self.tree_id).delete()  # bulk, no ORM help
            db.session.commit()
            self.assertIsNone(db.session.get(User, self.alice_id).adopted_tree_id)
            self.assertEqual(TreeMemory.query.count(), 0)
            self.assertEqual(db.session.execute(db.text("PRAGMA foreign_key_check")).all(), [])


if __name__ == "__main__":
    unittest.main()
