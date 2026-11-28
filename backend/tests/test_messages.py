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

    def create(self, content="Hello", user="alice", tree_id=None, **extra):
        return self.client.post(f"/trees/{tree_id or self.tree_id}/messages",
                                json={"content": content, **extra}, headers=self.headers(user))

    def test_create_and_list_by_multiple_adopters(self):
        first = self.create("  Hello!  ", author_id=self.bob_id)
        second = self.create("Welcome", user="bob")
        self.assertEqual(first.status_code, 201)
        self.assertEqual(second.status_code, 201)
        self.assertEqual(first.json["content"], "Hello!")
        self.assertEqual(first.json["author_id"], self.alice_id)
        self.assertEqual(first.json["author_username"], "alice")
        self.assertTrue(first.json["created_at"].endswith("Z"))
        result = self.client.get(f"/trees/{self.tree_id}/messages", headers=self.headers())
        self.assertEqual([m["id"] for m in result.json], [second.json["id"], first.json["id"]])
        self.assertEqual([m["author_username"] for m in result.json], ["bob", "alice"])

    def test_list_only_newer_messages(self):
        first = self.create("One").json["id"]
        second = self.create("Two", user="bob").json["id"]
        third = self.create("Three").json["id"]
        url = f"/trees/{self.tree_id}/messages"
        newer = self.client.get(url, query_string={"after_id": first}, headers=self.headers())
        self.assertEqual([m["id"] for m in newer.json], [third, second])
        none = self.client.get(url, query_string={"after_id": third}, headers=self.headers())
        self.assertEqual(none.json, [])
        bad = self.client.get(url, query_string={"after_id": "x"}, headers=self.headers())
        self.assertEqual(bad.status_code, 400)

    def test_only_adopters_can_write(self):
        response = self.create(user="admin")
        self.assertEqual(response.status_code, 403)
        self.assertIn("adopted", response.get_data(as_text=True))
        self.assertEqual(self.create(tree_id=self.other_tree_id).status_code, 403)
        with app.app_context():
            self.assertEqual(Message.query.count(), 0)
        # Everyone logged in can still read the wall.
        self.create()
        result = self.client.get(f"/trees/{self.tree_id}/messages", headers=self.headers("admin"))
        self.assertEqual(result.status_code, 200)
        self.assertEqual(len(result.json), 1)

    def test_empty_tree_and_invalid_input(self):
        self.assertEqual(self.client.get(f"/trees/{self.tree_id}/messages", headers=self.headers()).json, [])
        for content in ("", "   ", "x" * 281, None, 123):
            with self.subTest(content=content):
                self.assertEqual(self.create(content).status_code, 400)
        self.assertEqual(self.create("x" * 280).status_code, 201)
        self.assertEqual(self.create(tree_id=9999).status_code, 404)
        self.assertEqual(self.client.get("/trees/9999/messages", headers=self.headers()).status_code, 404)
        self.assertEqual(self.client.delete("/messages/9999", headers=self.headers()).status_code, 404)

    def test_authentication_and_deletion(self):
        message_id = self.create().json["id"]
        self.assertEqual(self.client.post(f"/trees/{self.tree_id}/messages", json={"content": "a"}).status_code, 401)
        self.assertEqual(self.client.get(f"/trees/{self.tree_id}/messages").status_code, 401)
        self.assertEqual(self.client.delete(f"/messages/{message_id}").status_code, 401)
        self.assertEqual(self.client.delete(f"/messages/{message_id}", headers=self.headers("bob")).status_code, 403)
        self.assertEqual(self.client.delete(f"/messages/{message_id}", headers=self.headers()).status_code, 204)
        message_id = self.create().json["id"]
        self.assertEqual(self.client.delete(f"/messages/{message_id}", headers=self.headers("admin")).status_code, 204)

    def test_admin_deletion_cleans_messages(self):
        self.create()
        self.create(user="bob")
        with self.client.session_transaction() as session:
            session["admin_uid"] = self.admin_id
            session["csrf"] = "test-csrf"
        response = self.client.post(f"/admin/users/{self.alice_id}/delete", data={"csrf": "test-csrf"})
        self.assertEqual(response.status_code, 302)
        with app.app_context():
            self.assertEqual([m.author_id for m in Message.query.all()], [self.bob_id])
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
