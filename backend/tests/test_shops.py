"""Partner shops (GET /shops): every city tree gets one within reach; Garching
has its StuCafés."""

import unittest

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Claim, Gift, Message, Notification, Tree, TreeMemory, User, db, haversine_m


class ShopTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        with app.app_context():
            assert_test_database(db)
            for model in (Claim, Gift, TreeMemory, Notification, Message, User, Tree):
                db.session.query(model).delete()
            # A few trees ~300-700 m apart in town, and one on the campus
            spots = [(48.1374, 11.5755), (48.1400, 11.5755), (48.1374, 11.5850),
                     (48.1450, 11.5600)]
            trees = [Tree(tree_code=f"t{i}", latitude=lat, longitude=lon, neighborhood="Altstadt")
                     for i, (lat, lon) in enumerate(spots)]
            trees.append(Tree(tree_code="campus", latitude=48.2683, longitude=11.6726,
                              neighborhood="Garching Forschungszentrum"))
            user = User(username="Alice", password_hash="x")
            db.session.add_all([*trees, user])
            db.session.commit()
            self.spots = spots
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()

    def test_shops_near_every_city_tree_and_stucafes_in_garching(self):
        shops = self.client.get("/shops", headers=self.headers).json
        names = {s["name"] for s in shops}
        self.assertIn("StuCafé Mensa Garching", names)
        self.assertIn("StuCafé Maschinenwesen", names)
        for lat, lon in self.spots:
            self.assertTrue(any(haversine_m(lat, lon, s["lat"], s["lon"]) <= 300 for s in shops))
        for s in shops:
            self.assertIn(s["kind"], ("bakery", "cafe", "kiosk"))
            self.assertTrue(set(s["items"]) <= {"brezn", "coffee", "water", "beer"})
        # Generated ones are not in Garching, and the same every time
        self.assertFalse(any(s["lat"] > 48.2 and not s["name"].startswith("StuCafé")
                             for s in shops))
        self.assertEqual(self.client.get("/shops", headers=self.headers).json, shops)


if __name__ == "__main__":
    unittest.main()
