"""Message API tests using a temporary SQLite database."""

import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Message, Notification, Tree, User, db


class MessageTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        self.ctx = app.app_context()
        self.ctx.push()
        assert_test_database(db)
        db.session.query(Notification).delete()
        db.session.query(Message).delete()
        db.session.query(Tree).delete()
        db.session.query(User).delete()
        db.session.commit()
        self.alice = User(username="alice", password_hash="unused")
        self.bob = User(username="bob", password_hash="unused")
        self.admin = User(username="admin", password_hash="unused", is_admin=True)
        self.tree = Tree(tree_code="original-code")
        self.other_tree = Tree(tree_code="other-code")
        # Only adopters may write on a tree: alice and bob adopted it.
        self.alice.adopted_tree = self.tree
        self.bob.adopted_tree = self.tree
        db.session.add_all([self.alice, self.bob, self.admin, self.tree, self.other_tree])
        db.session.commit()
        self.tree_id = self.tree.id
        self.other_tree_id = self.other_tree.id
        self.alice_id = self.alice.id
        self.bob_id = self.bob.id
        self.admin_id = self.admin.id
        self.tokens = {user.username: issue_token(user) for user in (self.alice, self.bob, self.admin)}
        self.client = app.test_client()
        self.ctx.pop()

    def tearDown(self):
        with app.app_context():
            db.session.remove()

    def headers(self, user="alice"):
        return {"Authorization": "Bearer " + self.tokens[user]}

    def create(self, content="Hello", user="alice", tree_id=None, to=None, **extra):
        # By default alice writes to bob and bob to alice.
        if to is None:
            to = self.bob_id if user != "bob" else self.alice_id
        return self.client.post(f"/trees/{tree_id or self.tree_id}/messages",
                                json={"content": content, "recipient_id": to, **extra},
                                headers=self.headers(user))

    def url(self):
        return f"/trees/{self.tree_id}/messages"

    def test_create_and_list_by_multiple_adopters(self):
        first = self.create("  Hello!  ", author_id=self.bob_id)
        second = self.create("Welcome", user="bob")
        self.assertEqual(first.status_code, 201)
        self.assertEqual(second.status_code, 201)
        self.assertEqual(first.json["content"], "Hello!")
        self.assertEqual(first.json["author_id"], self.alice_id)
        self.assertEqual(first.json["author_username"], "alice")
        self.assertEqual(first.json["recipient_username"], "bob")
        self.assertTrue(first.json["created_at"].endswith("Z"))
        result = self.client.get(self.url(), headers=self.headers())
        self.assertEqual([m["id"] for m in result.json], [second.json["id"], first.json["id"]])
        self.assertEqual([m["author_username"] for m in result.json], ["bob", "alice"])

    def test_list_only_newer_messages(self):
        first = self.create("One").json["id"]
        second = self.create("Two", user="bob").json["id"]
        third = self.create("Three").json["id"]
        newer = self.client.get(self.url(), query_string={"after_id": first}, headers=self.headers())
        self.assertEqual([m["id"] for m in newer.json], [third, second])
        none = self.client.get(self.url(), query_string={"after_id": third}, headers=self.headers())
        self.assertEqual(none.json, [])
        bad = self.client.get(self.url(), query_string={"after_id": "x"}, headers=self.headers())
        self.assertEqual(bad.status_code, 400)

    def test_only_adopters_can_write(self):
        response = self.create(user="admin")
        self.assertEqual(response.status_code, 403)
        self.assertIn("adopted", response.get_data(as_text=True))
        self.assertEqual(self.create(tree_id=self.other_tree_id).status_code, 403)
        with app.app_context():
            self.assertEqual(Message.query.count(), 0)

    def test_messages_only_for_author_and_recipient(self):
        with app.app_context():
            carol = User(username="carol", password_hash="unused", adopted_tree_id=self.tree_id)
            db.session.add(carol)
            # A message from the old public wall: nobody sees it any more.
            db.session.add(Message(tree_id=self.tree_id, author_id=self.alice_id, content="Old"))
            db.session.commit()
            self.tokens["carol"] = issue_token(carol)
        message = self.create("Just for you")
        self.assertEqual(message.status_code, 201)
        for user, expected in (("alice", 1), ("bob", 1), ("carol", 0), ("admin", 0)):
            with self.subTest(user=user):
                self.assertEqual(len(self.client.get(self.url(), headers=self.headers(user)).json), expected)
        with app.app_context():
            notified = Notification.query.filter_by(message_id=message.json["id"]).all()
            self.assertEqual([n.user_id for n in notified], [self.bob_id])
            self.assertIn("waiting", notified[0].to_dict()["title"])

    def test_recipient_must_be_fellow_adopter(self):
        missing = self.client.post(self.url(), json={"content": "Hi"}, headers=self.headers())
        self.assertEqual(missing.status_code, 400)
        for recipient_id in (self.admin_id, self.alice_id, 9999, "bob", True):
            with self.subTest(recipient_id=recipient_id):
                self.assertEqual(self.create(to=recipient_id).status_code, 400)
        with app.app_context():
            self.assertEqual(Message.query.count(), 0)

    def test_reading_deletes_messages(self):
        message_id = self.create().json["id"]
        read = f"/messages/{message_id}/read"
        self.assertEqual(self.client.post(read, headers=self.headers("alice")).status_code, 403)
        self.assertEqual(self.client.post(read, headers=self.headers("admin")).status_code, 403)
        self.assertEqual(self.client.post(read, headers=self.headers("bob")).status_code, 204)
        with app.app_context():
            self.assertIsNone(db.session.get(Message, message_id))
            self.assertEqual(Notification.query.count(), 0)
        self.assertEqual(self.client.post(read, headers=self.headers("bob")).status_code, 404)
        self.assertEqual(self.client.get(self.url(), headers=self.headers()).json, [])

    def test_only_adopters_read_messages(self):
        message_id = self.create().json["id"]
        # Bob leaves the tree: its messages are hidden from him and he cannot read them.
        self.assertEqual(self.client.delete(f"/trees/{self.tree_id}/adopt",
                                            headers=self.headers("bob")).status_code, 204)
        self.assertEqual(self.client.get(self.url(), headers=self.headers("bob")).json, [])
        read = f"/messages/{message_id}/read"
        self.assertEqual(self.client.post(read, headers=self.headers("bob")).status_code, 403)
        with app.app_context():
            self.assertIsNotNone(db.session.get(Message, message_id))
        # Back at the tree, the message is still waiting for him.
        self.assertEqual(self.client.post(f"/trees/{self.tree_id}/adopt",
                                          headers=self.headers("bob")).status_code, 201)
        self.assertEqual(len(self.client.get(self.url(), headers=self.headers("bob")).json), 1)
        self.assertEqual(self.client.post(read, headers=self.headers("bob")).status_code, 204)

    def test_empty_tree_and_invalid_input(self):
        self.assertEqual(self.client.get(self.url(), headers=self.headers()).json, [])
        for content in ("", "   ", "x" * 281, None, 123):
            with self.subTest(content=content):
                self.assertEqual(self.create(content).status_code, 400)
        self.assertEqual(self.create("x" * 280).status_code, 201)
        self.assertEqual(self.create(tree_id=9999).status_code, 404)
        self.assertEqual(self.client.get("/trees/9999/messages", headers=self.headers()).status_code, 404)
        self.assertEqual(self.client.delete("/messages/9999", headers=self.headers()).status_code, 404)

    def test_authentication_and_deletion(self):
        message_id = self.create().json["id"]
        self.assertEqual(self.client.post(f"/trees/{self.tree_id}/messages", json={"content": "a", "recipient_id": self.bob_id}).status_code, 401)
        self.assertEqual(self.client.get(f"/trees/{self.tree_id}/messages").status_code, 401)
        self.assertEqual(self.client.delete(f"/messages/{message_id}").status_code, 401)
        self.assertEqual(self.client.delete(f"/messages/{message_id}", headers=self.headers("bob")).status_code, 403)
        self.assertEqual(self.client.delete(f"/messages/{message_id}", headers=self.headers()).status_code, 204)
        message_id = self.create().json["id"]
        self.assertEqual(self.client.delete(f"/messages/{message_id}", headers=self.headers("admin")).status_code, 204)

    def test_admin_deletion_cleans_messages(self):
        with app.app_context():
            carol = User(username="carol", password_hash="unused", adopted_tree_id=self.tree_id)
            db.session.add(carol)
            db.session.commit()
            carol_id = carol.id
        self.create()
        self.create(user="bob")
        self.create("For carol", user="bob", to=carol_id)
        with self.client.session_transaction() as session:
            session["admin_uid"] = self.admin_id
            session["csrf"] = "test-csrf"
        response = self.client.post(f"/admin/users/{self.alice_id}/delete", data={"csrf": "test-csrf"})
        self.assertEqual(response.status_code, 302)
        with app.app_context():
            # Messages alice wrote and those left for her are gone.
            self.assertEqual([m.content for m in Message.query.all()], ["For carol"])
        response = self.client.post(f"/admin/trees/{self.tree_id}/delete", data={"csrf": "test-csrf"})
        self.assertEqual(response.status_code, 302)
        with app.app_context():
            self.assertEqual(Message.query.count(), 0)

    def test_admin_message_list_search_and_dashboard(self):
        self.create("First message")
        self.create("<b>Second message</b>", user="bob")
        with self.client.session_transaction() as session:
            session["admin_uid"] = self.admin_id
            session["csrf"] = "test-csrf"
        response = self.client.get("/admin/messages")
        self.assertEqual(response.status_code, 200)
        html = response.get_data(as_text=True)
        self.assertLess(html.index("&lt;b&gt;Second message"), html.index("First message"))
        self.assertIn("original-code", html)
        self.assertIn("bob", html)
        self.assertIn("Created (UTC)", html)
        for query, expected, absent in (("first", "First message", "Second message"),
                                        ("bob", "Second message", "First message"),
                                        ("original-code", "First message", "No messages found"),
                                        (str(self.tree_id), "First message", "No messages found")):
            with self.subTest(query=query):
                result = self.client.get("/admin/messages", query_string={"q": query}).get_data(as_text=True)
                self.assertIn(expected, result)
                self.assertNotIn(absent, result)
        self.assertIn("No messages found", self.client.get(
            "/admin/messages?tree_id=9999").get_data(as_text=True))
        self.assertIn("View messages for this tree", self.client.get(
            f"/admin/trees/{self.tree_id}").get_data(as_text=True))
        dashboard = self.client.get("/admin/").get_data(as_text=True)
        self.assertIn('<div class="muted">Messages</div>\n    <div class="value">2</div>', dashboard)

    def test_admin_message_access_csrf_and_delete(self):
        message_id = self.create().json["id"]
        self.assertEqual(self.client.get("/admin/messages").status_code, 302)
        with self.client.session_transaction() as session:
            session["admin_uid"] = self.bob_id
            session["csrf"] = "test-csrf"
        self.assertEqual(self.client.get("/admin/messages").status_code, 302)
        self.assertEqual(self.client.post(f"/admin/messages/{message_id}/delete",
                                          data={"csrf": "test-csrf"}).status_code, 302)
        with self.client.session_transaction() as session:
            session["admin_uid"] = self.admin_id
        self.assertEqual(self.client.post(f"/admin/messages/{message_id}/delete",
                                          data={"csrf": "wrong"}).status_code, 400)
        with app.app_context():
            self.assertIsNotNone(db.session.get(Message, message_id))
        self.assertEqual(self.client.post("/admin/messages/9999/delete",
                                          data={"csrf": "test-csrf"}).status_code, 404)
        response = self.client.post(f"/admin/messages/{message_id}/delete",
                                    data={"csrf": "test-csrf"}, follow_redirects=True)
        self.assertEqual(response.status_code, 200)
        self.assertIn(f"Deleted message #{message_id}", response.get_data(as_text=True))
        with app.app_context():
            self.assertIsNone(db.session.get(Message, message_id))


if __name__ == "__main__":
    unittest.main()
