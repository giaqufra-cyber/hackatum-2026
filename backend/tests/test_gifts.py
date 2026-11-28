"""Gift, claim and redeem API tests using a temporary SQLite database."""

import unittest
from datetime import timedelta

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Claim, Gift, Message, NoteNotification, NoteRead, Notification, Tree, User, db
from gifts import normalize_code


class GiftTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (NoteNotification, NoteRead, Claim, Gift, Notification, Message, Tree, User):
                db.session.query(model).delete()
            db.session.commit()
            tree = Tree(tree_code="gift-tree")
            # Only adopters take gifts and read notes: dave did not adopt the tree.
            users = [User(username=n, password_hash="unused", adopted_tree=tree)
                     for n in ("alice", "bob", "carol")]
            users.append(User(username="dave", password_hash="unused"))
            db.session.add_all([*users, tree])
            db.session.commit()
            self.tree_id = tree.id
            self.tokens = {u.username: issue_token(u) for u in users}
        self.client = app.test_client()

    def tearDown(self):
        with app.app_context():
            db.session.remove()

    def headers(self, user="alice"):
        return {"Authorization": "Bearer " + self.tokens[user]}

    def give(self, user="alice", **body):
        body = {"tier": "thing", "note": "Für dich", "item": "brezn", "shop_id": "s1", **body}
        return self.client.post(f"/trees/{self.tree_id}/gifts", json=body, headers=self.headers(user))

    def claim(self, gift_id, user="bob"):
        return self.client.post(f"/gifts/{gift_id}/claim", headers=self.headers(user))

    def redeem(self, code, shop_id="s1", user="carol"):
        return self.client.post("/claims/redeem", json={"code": code, "shop_id": shop_id},
                                headers=self.headers(user))

    def test_give_take_redeem(self):
        gift = self.give(anonymous=True)
        self.assertEqual(gift.status_code, 201)
        self.assertEqual(gift.json["price_cents"], 150)
        self.assertIsNone(gift.json["author_username"])
        self.assertTrue(gift.json["mine"])
        gift_id = gift.json["id"]

        # The note is sealed for others until they take the gift.
        listed = self.client.get(f"/trees/{self.tree_id}/gifts", headers=self.headers("bob")).json
        self.assertEqual(len(listed), 1)
        self.assertIsNone(listed[0]["note"])
        self.assertIsNone(listed[0]["claim"])

        claim = self.claim(gift_id)
        self.assertEqual(claim.status_code, 201)
        code = claim.json["code"]
        self.assertRegex(code, r"^RB-[A-Z2-9]{3}-[A-Z2-9]{3}$")
        self.assertEqual(claim.json["gift"]["note"], "Für dich")
        self.assertEqual(self.claim(gift_id, user="carol").status_code, 409)

        # Others see that it was taken, but not the code.
        listed = self.client.get(f"/trees/{self.tree_id}/gifts", headers=self.headers("carol")).json
        self.assertIsNone(listed[0]["claim"]["code"])

        self.assertEqual(self.redeem("RB-ZZZ-ZZZ").json["status"], "unknown")
        self.assertEqual(self.redeem(code, shop_id="s2").json["status"], "wrong_shop")
        result = self.redeem(code.lower().replace("-", " "))
        self.assertEqual(result.json["status"], "ok")
        self.assertEqual(result.json["claim"]["code"], code)
        self.assertIsNotNone(result.json["claim"]["redeemed_at"])
        self.assertEqual(self.redeem(code).json["status"], "already_redeemed")

        mine = self.client.get("/me/claims", headers=self.headers("bob")).json
        self.assertIsNotNone(mine[0]["redeemed_at"])
        shop = self.client.get("/shops/s1/gifts", headers=self.headers("carol")).json
        self.assertEqual([g["id"] for g in shop], [gift_id])
        self.assertEqual(self.client.get("/shops/s2/gifts", headers=self.headers()).json, [])

    def test_weekly_limit_and_expiry(self):
        first, second = self.give().json["id"], self.give().json["id"]
        code = self.claim(first).json["code"]
        response = self.claim(second)
        self.assertEqual(response.status_code, 429)
        self.assertIn("per week", response.get_data(as_text=True))
        with app.app_context():
            claim = Claim.query.filter_by(code=code).one()
            claim.created_at -= timedelta(days=8)
            claim.expires_at -= timedelta(days=8)
            db.session.commit()
        self.assertEqual(self.redeem(code).json["status"], "expired")
        self.assertEqual(self.claim(second).status_code, 201)

    def test_an_unredeemed_code_that_ran_out_frees_the_gift_and_the_week(self):
        first, second = self.give().json["id"], self.give().json["id"]
        code = self.claim(first).json["code"]
        self.assertEqual(self.claim(second).status_code, 429)
        with app.app_context():  # 31 minutes later, never shown at the shop
            claim = Claim.query.filter_by(code=code).one()
            claim.created_at -= timedelta(minutes=31)
            claim.expires_at -= timedelta(minutes=31)
            db.session.commit()
        # The shop is told the code ran out
        self.assertEqual(self.redeem(code).json["status"], "expired")
        # The gift hangs again, for everyone
        listed = self.client.get(f"/trees/{self.tree_id}/gifts", headers=self.headers("carol")).json
        self.assertEqual([g["claim"] for g in listed if g["id"] == first], [None])
        self.assertEqual(self.client.get("/me/claims", headers=self.headers("bob")).json, [])
        # …and bob may take a gift again this week
        code = self.claim(second).json["code"]
        self.assertEqual(self.redeem(code).json["status"], "ok")
        # A redeemed gift still counts for the week
        self.assertEqual(self.claim(first).status_code, 429)
        self.assertEqual(self.claim(first, user="carol").status_code, 201)

    def test_validation(self):
        for body in ({"tier": "gold"}, {"note": ""}, {"note": "x" * 201}, {"item": "caviar"},
                     {"shop_id": ""}, {"tier": "words", "note": " "},
                     {"tier": "time", "care": "water"},  # no photo
                     {"tier": "time", "care": "water", "report": "noise", "has_photo": True},
                     {"tier": "time", "report": "fire"}):
            with self.subTest(body=body):
                self.assertEqual(self.give(**body).status_code, 400)
        self.assertEqual(self.give(tier="words", note="Hi").status_code, 201)
        self.assertEqual(self.give(tier="time", note="", report="fullBin").status_code, 201)
        care = self.give(tier="time", note="", care="cleanPit", has_photo=True)
        self.assertEqual(care.status_code, 201)
        self.assertIsNone(care.json["item"])
        self.assertEqual(self.claim(care.json["id"]).status_code, 400)
        self.assertEqual(self.client.post("/trees/9999/gifts", json={"tier": "words", "note": "x"},
                                          headers=self.headers()).status_code, 404)
        self.assertEqual(self.claim(9999).status_code, 404)
        self.assertEqual(self.client.post("/claims/redeem", json={}, headers=self.headers()).status_code, 400)
        self.assertEqual(self.client.post(f"/trees/{self.tree_id}/gifts",
                                          json={"tier": "words", "note": "x"}).status_code, 401)
        with app.app_context():
            self.assertEqual(Gift.query.count(), 3)

    def test_deleting_the_tree_removes_gifts_and_claims(self):
        self.claim(self.give().json["id"])
        with app.app_context():
            db.session.delete(db.session.get(Tree, self.tree_id))
            db.session.commit()
            self.assertEqual((Gift.query.count(), Claim.query.count()), (0, 0))

    def test_only_adopters_take_gifts_and_read_notes(self):
        thing_id = self.give().json["id"]
        note_id = self.give(tier="words", note="Servus").json["id"]
        taken = self.claim(thing_id, user="dave")
        self.assertEqual(taken.status_code, 403)
        self.assertIn("adopted", taken.get_data(as_text=True))
        self.assertEqual(self.read(note_id, "dave").status_code, 403)
        # Nothing was used up: adopters still find both.
        self.assertEqual(self.claim(thing_id).status_code, 201)
        self.assertEqual(self.read(note_id, "bob").status_code, 200)

    def test_normalize_code(self):
        for raw in ("RB-ABC-DEF", "rb abc def", "abcdef", "RBABCDEF"):
            self.assertEqual(normalize_code(raw), "RB-ABC-DEF")
        self.assertIsNone(normalize_code("abc"))

    def notes(self, user="bob"):
        listed = self.client.get(f"/trees/{self.tree_id}/gifts", headers=self.headers(user)).json
        return [g for g in listed if g["tier"] == "words"]

    def read(self, note_id, user):
        return self.client.post(f"/gifts/{note_id}/read", headers=self.headers(user))

    def test_each_person_reads_a_note_once(self):
        note_id = self.give(tier="words", note="Servus").json["id"]
        # Sealed for everyone, its author too, until they read it.
        for user in ("alice", "bob", "carol"):
            self.assertIsNone(self.notes(user)[0]["note"])
            self.assertFalse(self.notes(user)[0]["read"])
        # Bob reads it: gone from the tree for bob only.
        read = self.read(note_id, "bob")
        self.assertEqual(read.status_code, 200)
        self.assertEqual(read.json["note"], "Servus")
        self.assertTrue(read.json["read"])
        self.assertEqual(self.notes("bob"), [])
        self.assertEqual(len(self.notes("carol")), 1)
        self.assertEqual(len(self.notes("alice")), 1)
        self.assertEqual(self.read(note_id, "bob").status_code, 404)
        # Carol and its author read it too, each for themselves.
        self.assertEqual(self.read(note_id, "carol").status_code, 200)
        self.assertEqual(self.notes("carol"), [])
        self.assertEqual(len(self.notes("alice")), 1)
        self.assertEqual(self.read(note_id, "alice").status_code, 200)
        self.assertEqual(self.notes("alice"), [])
        # It still counts as a gift its author gave.
        self.assertEqual(self.client.get("/me/stats", headers=self.headers()).json["gifts_given"], 1)
        # Only notes can be read this way.
        thing_id = self.give().json["id"]
        self.assertEqual(self.read(thing_id, "bob").status_code, 404)

    def test_pinned_notes_stay(self):
        self.assertEqual(self.give(pinned=True).status_code, 400)  # not a note
        self.assertEqual(self.give(tier="words", note="Hi", pinned="yes").status_code, 400)
        note_id = self.give(tier="words", note="Stays", pinned=True).json["id"]
        # Everyone can read a pinned note, as often as they like.
        self.assertEqual(self.notes()[0]["note"], "Stays")
        for user in ("bob", "bob", "carol"):
            self.assertEqual(self.read(note_id, user).status_code, 200)
        self.assertEqual(len(self.notes("bob")), 1)
        # Only the author pins and unpins. Unpinned, it is gone for those who
        # read it, but still there for those who didn't.
        pin = f"/gifts/{note_id}/pin"
        self.assertEqual(self.client.put(pin, json={"pinned": False}, headers=self.headers("bob")).status_code, 403)
        self.assertEqual(self.client.put(pin, json={}, headers=self.headers()).status_code, 400)
        self.assertFalse(self.client.put(pin, json={"pinned": False}, headers=self.headers()).json["pinned"])
        self.assertEqual(self.notes("bob"), [])
        self.assertEqual(self.notes("carol"), [])
        self.assertEqual(len(self.notes("alice")), 1)
        self.assertIsNone(self.notes("alice")[0]["note"])

    def test_deleting_a_user_removes_their_reads(self):
        note_id = self.give(tier="words", note="Hi").json["id"]
        self.read(note_id, "bob")
        with app.app_context():
            db.session.delete(User.query.filter_by(username="bob").one())
            db.session.commit()
            self.assertEqual(NoteRead.query.count(), 0)
            self.assertIsNotNone(db.session.get(Gift, note_id))

    def test_my_stats(self):
        empty = self.client.get("/me/stats", headers=self.headers()).json
        self.assertEqual(empty, {"gifts_given": 0, "care_actions": 0, "wall_posts": 0})

        self.give()
        self.give(anonymous=True)
        self.give(tier="time", care="water", has_photo=True)
        self.give(tier="time", report="fullBin")
        self.give(user="bob")
        with app.app_context():
            alice = User.query.filter_by(username="alice").one()
            bob = User.query.filter_by(username="bob").one()
            alice.adopted_tree_id = bob.adopted_tree_id = self.tree_id
            db.session.commit()
            bob_id = bob.id
        self.client.post(f"/trees/{self.tree_id}/messages",
                         json={"content": "Servus", "recipient_id": bob_id}, headers=self.headers())

        stats = self.client.get("/me/stats", headers=self.headers()).json
        self.assertEqual(stats, {"gifts_given": 4, "care_actions": 1, "wall_posts": 1})


if __name__ == "__main__":
    unittest.main()
