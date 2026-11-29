"""Usernames are matched without upper/lower case: "alice" signs in as "Alice"."""

import unittest

from test_support import assert_test_database

from app import app
from db import User, db


class LoginTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            User.query.delete()
            user = User(username="Alice")
            user.set_password("password1")
            db.session.add(user)
            db.session.commit()
        self.client = app.test_client()

    def test_login_ignores_case(self):
        for typed in ("Alice", "alice", "ALICE", " alice "):
            response = self.client.post("/auth/login",
                                        json={"username": typed, "password": "password1"})
            self.assertEqual(response.status_code, 200, typed)
            self.assertEqual(response.json["user"]["username"], "Alice")
        wrong = self.client.post("/auth/login", json={"username": "alice", "password": "nope"})
        self.assertEqual(wrong.status_code, 401)

    def test_names_differing_only_in_case_are_taken(self):
        response = self.client.post("/auth/register",
                                    json={"username": "alice", "password": "password2"})
        self.assertEqual(response.status_code, 409)
        response = self.client.post("/auth/register",
                                    json={"username": "Bob", "password": "password2"})
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json["user"]["username"], "Bob")


if __name__ == "__main__":
    unittest.main()
