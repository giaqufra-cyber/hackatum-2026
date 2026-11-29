"""Seasonal model geometry, API selection and export tests."""

import json
import struct
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from test_support import assert_test_database

from app import app
from auth import issue_token
from db import Tree, User, db
from scripts.stylize import MODEL_MODES, SEASONS, build_stylized_glb, resolve_season


def read_glb(data):
    magic, version, total = struct.unpack_from("<4sII", data)
    json_size, json_type = struct.unpack_from("<I4s", data, 12)
    bin_size, bin_type = struct.unpack_from("<I4s", data, 20 + json_size)
    blob = data[28 + json_size:]
    assert (magic, version, total) == (b"glTF", 2, len(data))
    assert (json_type, bin_type, bin_size) == (b"JSON", b"BIN\0", len(blob))
    document = json.loads(data[20:20 + json_size])
    return document, blob


def geometry_by_material(data):
    document, blob = read_glb(data)
    geometry = {}
    for part in document["meshes"][0]["primitives"]:
        name = document["materials"][part["material"]]["name"]
        position = document["accessors"][part["attributes"]["POSITION"]]
        normal = document["accessors"][part["attributes"]["NORMAL"]]
        assert position["count"] == normal["count"] and position["count"] % 3 == 0
        view = document["bufferViews"][position["bufferView"]]
        start = view["byteOffset"]
        geometry[name] = blob[start:start + view["byteLength"]]
    return geometry


def sample(tree_type, code="sample"):
    return SimpleNamespace(id=1, tree_code=code, type=tree_type, height=12, dbh=0.35,
                           crown_start_height=4, crown_diameter_max=6, crown_profile=None)


class SeasonalGeometryTests(unittest.TestCase):
    def test_munich_season_boundaries(self):
        for month, offset, before, after in ((3, 1, "winter", "spring"), (6, 2, "spring", "summer"),
                                             (9, 2, "summer", "autumn"), (12, 1, "autumn", "winter")):
            boundary = datetime(2026, month, 1, tzinfo=timezone.utc) - timedelta(hours=offset)
            with self.subTest(month=month):
                self.assertEqual(resolve_season(now=boundary - timedelta(seconds=1)), before)
                self.assertEqual(resolve_season(now=boundary), after)

    def test_deciduous_variants_and_seasonal_ground(self):
        tree = sample("Malus domestica")
        models = {season: build_stylized_glb(tree, "low", season=season) for season in SEASONS}
        shapes = {season: geometry_by_material(data) for season, data in models.items()}
        palettes = [read_glb(data)[0]["materials"] for data in models.values()]
        self.assertEqual(len({json.dumps(palette) for palette in palettes}), 4)
        self.assertIn("accent", shapes["spring"])
        self.assertIn("accent", shapes["autumn"])
        self.assertNotIn("accent", shapes["summer"])
        self.assertNotIn("leaves_dark", shapes["winter"])
        self.assertNotIn("leaves_light", shapes["winter"])
        self.assertGreater(len(shapes["winter"]["bark"]), len(shapes["summer"]["bark"]))
        self.assertIn("flower_center", shapes["spring"])
        self.assertNotIn("flower_center", shapes["summer"])
        self.assertIn("ground_snow", shapes["winter"])
        self.assertNotIn("grass", shapes["winter"])
        self.assertNotIn("flower_stem", shapes["winter"])
        for season in ("spring", "winter"):
            bare_model = build_stylized_glb(tree, "low", ground=False, season=season)
            tree_shapes = geometry_by_material(bare_model)
            self.assertEqual(tree_shapes, {name: shapes[season][name] for name in tree_shapes})
            self.assertFalse({"ground_snow", "grass", "flower_stem"} & tree_shapes.keys())
        self.assertEqual(models["summer"], build_stylized_glb(tree, "low", season="summer"))
        other = build_stylized_glb(sample(tree.type, "another"), "low", season="summer")
        self.assertNotEqual(shapes["summer"]["leaves_dark"], geometry_by_material(other)["leaves_dark"])

    def test_winter_evergreens_retain_needles_and_larch_loses_them(self):
        for species in ("Picea abies", "Taxus baccata", "Larix decidua"):
            with self.subTest(species=species):
                model = build_stylized_glb(sample(species), "low", ground=False, season="winter")
                geometry = geometry_by_material(model)
                self.assertIn("snow", geometry)
                self.assertNotIn("grass", geometry)
                self.assertEqual("leaves_dark" in geometry, species != "Larix decidua")

    def test_festival_models_keep_the_base_tree_and_add_distinct_decorations(self):
        cases = (("easter", "spring", "easter_egg_band"),
                 ("oktoberfest", "autumn", "oktoberfest_diamonds"),
                 ("halloween", "autumn", "halloween_bats"),
                 ("silvester", "winter", "silvester_ornament_1"),
                 ("fasching", "winter", "fasching_gold_trim"),
                 ("sankt_martin", "autumn", "sankt_martin_lantern_paper"))
        for species in ("Acer platanoides", "Picea abies"):
            tree = sample(species)
            for mode, season, decoration in cases:
                with self.subTest(species=species, mode=mode):
                    base = geometry_by_material(build_stylized_glb(tree, "low", False, season=season))
                    data = build_stylized_glb(tree, "low", False, mode=mode)
                    festival = geometry_by_material(data)
                    self.assertEqual(base, {name: festival[name] for name in base})
                    self.assertIn(decoration, festival)
                    if species == "Picea abies" and mode == "silvester":
                        self.assertIn("silvester_canopy_0", festival)
                    self.assertFalse(any(name.startswith(f"{mode}_ground_") for name in festival))
                    extras = read_glb(data)[0]["nodes"][0]["extras"]
                    self.assertEqual(extras, {"season": season, "mode": mode})
                    self.assertEqual(data, build_stylized_glb(tree, "low", False, mode=mode))

    def test_christmas_canopy_and_new_ground_decorations(self):
        tree = sample("Larix decidua")
        model = build_stylized_glb(tree, "low", mode="christmas")
        geometry = geometry_by_material(model)
        self.assertTrue({"snow", "ground_snow", "christmas_ornament_0"} <= geometry.keys())
        materials = read_glb(model)[0]["materials"]
        foliage = [item["pbrMetallicRoughness"]["baseColorFactor"][:3] for item in materials
                   if item["name"].startswith("leaves_")]
        self.assertTrue(foliage)
        self.assertTrue(all(g > max(r, b) for r, g, b in foliage))
        for mode, ground_mesh in (("oktoberfest", "oktoberfest_ground_foam"),
                                  ("halloween", "halloween_ground_headstones"),
                                  ("easter", "easter_ground_bunny"),
                                  ("silvester", "silvester_ground_sparkler_0"),
                                  ("fasching", "fasching_ground_mask_0"),
                                  ("sankt_martin", "sankt_martin_ground_paper")):
            with self.subTest(mode=mode):
                self.assertIn(ground_mesh, geometry_by_material(build_stylized_glb(tree, "low", mode=mode)))
                self.assertNotIn(ground_mesh, geometry_by_material(
                    build_stylized_glb(tree, "low", ground=False, mode=mode)))


class SeasonalModelRouteTests(unittest.TestCase):
    def setUp(self):
        with app.app_context():
            assert_test_database(db)
            self.tree = Tree(tree_code="season-test", type="Acer platanoides", height=12)
            user = User(username="season-test", password_hash="unused", is_admin=True)
            db.session.add_all([self.tree, user])
            db.session.commit()
            self.tree_id, self.user_id = self.tree.id, user.id
            self.headers = {"Authorization": f"Bearer {issue_token(user)}"}
        self.client = app.test_client()

    def tearDown(self):
        with app.app_context():
            db.session.delete(db.session.get(Tree, self.tree_id))
            db.session.delete(db.session.get(User, self.user_id))
            db.session.commit()

    def test_api_defaults_to_current_season_and_accepts_override(self):
        url = f"/trees/{self.tree_id}/model?detail=low&ground=false"
        with patch("scripts.stylize.datetime") as clock:
            clock.now.return_value = datetime(2026, 12, 24, tzinfo=timezone.utc)
            automatic = self.client.get(url, headers=self.headers)
            summer = self.client.get(url + "&mode=summer", headers=self.headers)
        for response, season in ((automatic, "winter"), (summer, "summer")):
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.mimetype, "model/gltf-binary")
            self.assertEqual(response.headers["X-Tree-Season"], season)
            self.assertEqual(read_glb(response.data)[0]["nodes"][0]["extras"]["season"], season)
        self.assertTrue(automatic.cache_control.no_cache)
        self.assertNotIn("grass", geometry_by_material(summer.data))
        self.assertEqual(self.client.get(url + "&mode=monsoon", headers=self.headers).status_code, 400)

    def test_admin_download_and_all_mode_exports(self):
        with self.client.session_transaction() as session:
            session["admin_uid"] = self.user_id
        response = self.client.get(f"/admin/trees/{self.tree_id}/model?style=cute&mode=christmas&detail=low")
        self.assertEqual(response.status_code, 200)
        self.assertIn("cute_christmas_low.glb", response.headers["Content-Disposition"])
        self.assertEqual(response.headers["X-Tree-Season"], "winter")
        with tempfile.TemporaryDirectory() as folder:
            result = app.test_cli_runner().invoke(args=["export-cute", "--out", folder, "--detail", "low"])
            self.assertEqual(result.exit_code, 0, result.output)
            paths = sorted((Path(folder) / "season-test_cute").glob("*.glb"))
            self.assertEqual(len(paths), 11)
            self.assertEqual({path.stem for path in paths}, set(MODEL_MODES))
            self.assertFalse(list(Path(folder).glob("season-test_cute_*.glb")))
            for path in paths:
                model = self.client.get(f"/trees/{self.tree_id}/model?mode={path.stem}&detail=low&birds=false",
                                        headers=self.headers)
                self.assertEqual(model.status_code, 200)
                self.assertEqual(model.headers["X-Tree-Mode"], path.stem)
                self.assertEqual(path.read_bytes(), model.data)
