"""Migration tests using a temporary copy of the existing SQLite database."""

import csv
from contextlib import closing
import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from test_support import assert_test_database
from app import app
from auth import issue_token
from db import Tree, User, db
from scripts.import_tree_metadata import CSV_PATH, import_metadata

BACKEND = Path(__file__).resolve().parents[1]


def snapshot(connection, table):
    return connection.execute(f'SELECT * FROM "{table}" ORDER BY rowid').fetchall()


class MetadataMigrationTests(unittest.TestCase):
    def test_real_database_copy_and_repeat(self):
        source = BACKEND / "trees.db"
        with tempfile.TemporaryDirectory() as folder:
            copy = Path(folder) / "copy.db"
            with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as original, closing(sqlite3.connect(copy)) as target:
                original.backup(target)
            with closing(sqlite3.connect(copy)) as conn:
                tables = [name for name in ("trees", "users", "messages", "notifications")
                          if conn.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,)).fetchone()]
                original_columns = [c[1] for c in conn.execute("PRAGMA table_info(trees)")]
                before = {name: snapshot(conn, name) for name in tables}
            for _ in range(2):
                count, backup = import_metadata(copy)
                self.assertEqual(count, 1500)
                self.assertTrue(backup.is_file())
                with closing(sqlite3.connect(copy)) as conn:
                    self.assertEqual(conn.execute("SELECT count(*) FROM trees WHERE typeof(age)='integer' AND age > 0").fetchone()[0], 1500)
                    after = conn.execute('SELECT ' + ','.join('"' + col + '"' for col in original_columns) + ' FROM trees ORDER BY rowid').fetchall()
                    self.assertEqual(before["trees"], after)
                    for table in tables:
                        if table != "trees":
                            self.assertEqual(before[table], snapshot(conn, table))
                    values = conn.execute("SELECT tree_code, age, introduction, neighborhood FROM trees ORDER BY tree_code").fetchall()
                    if _ == 0:
                        first = values
                    else:
                        self.assertEqual(values, first)
            with CSV_PATH.open(encoding="utf-8-sig", newline="") as source:
                expected = sorted((r["tree_code"], int(r["age"]), r["introduction"], r["neighborhood"])
                                  for r in csv.DictReader(source))
            self.assertEqual(first, expected)

    def test_invalid_rows_and_missing_tree_roll_back(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "test.db"
            csv_path = Path(folder) / "test.csv"
            with CSV_PATH.open(encoding="utf-8-sig", newline="") as f:
                rows = list(csv.DictReader(f))
            with closing(sqlite3.connect(path)) as conn:
                conn.execute("CREATE TABLE trees (id INTEGER PRIMARY KEY, tree_code TEXT UNIQUE)")
                conn.executemany("INSERT INTO trees (tree_code) VALUES (?)", [(r["tree_code"],) for r in rows])
                conn.commit()
            def write():
                with csv_path.open("w", encoding="utf-8", newline="") as f:
                    writer = csv.DictWriter(f, fieldnames=["tree_code", "age", "introduction", "neighborhood"])
                    writer.writeheader()
                    writer.writerows(rows)
            original = rows[0].copy()
            for field, value in (("age", "0"), ("age", "1.5"), ("tree_code", rows[1]["tree_code"]),
                                 ("tree_code", "missing-code")):
                rows[0] = {**original, field: value}
                write()
                with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                    import_metadata(path, csv_path)
                with closing(sqlite3.connect(path)) as conn:
                    self.assertEqual([c[1] for c in conn.execute("PRAGMA table_info(trees)")], ["id", "tree_code"])
                    self.assertEqual(conn.execute("SELECT count(*) FROM trees").fetchone()[0], 1500)
                rows[0] = original.copy()
            write()
            with closing(sqlite3.connect(path)) as conn:
                conn.execute("CREATE TRIGGER fail_update BEFORE UPDATE ON trees BEGIN SELECT RAISE(ABORT, 'test failure'); END")
                conn.commit()
            with self.assertRaises(sqlite3.IntegrityError):
                import_metadata(path, csv_path)
            with closing(sqlite3.connect(path)) as conn:
                self.assertEqual([c[1] for c in conn.execute("PRAGMA table_info(trees)")], ["id", "tree_code"])

    def test_script_reads_database_url(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "copy.db"
            with closing(sqlite3.connect((BACKEND / "trees.db").as_uri() + "?mode=ro", uri=True)) as source, closing(sqlite3.connect(path)) as target:
                source.backup(target)
            env = {**os.environ, "DATABASE_URL": f"sqlite:///{path}"}
            result = subprocess.run([sys.executable, str(BACKEND / "scripts/import_tree_metadata.py")],
                                    cwd=folder, env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("1500 trees", result.stdout)


class MetadataAPITests(unittest.TestCase):
    def test_tree_endpoints_and_admin(self):
        with app.app_context():
            assert_test_database(db)
            user = User(username="metadata-test", password_hash="unused", is_admin=True)
            tree = Tree(tree_code="metadata-test", age=38, introduction="Grüße aus München", neighborhood="Au")
            db.session.add_all([user, tree])
            db.session.commit()
            token, tree_id, user_id = issue_token(user), tree.id, user.id
        client = app.test_client()
        headers = {"Authorization": f"Bearer {token}"}
        detail = client.get(f"/trees/{tree_id}", headers=headers)
        listed = client.get("/trees", headers=headers)
        self.assertEqual(detail.status_code, 200)
        self.assertEqual(listed.status_code, 200)
        for data in (detail.json, next(t for t in listed.json if t["id"] == tree_id)):
            self.assertEqual((data["age"], data["introduction"], data["neighborhood"]), (38, "Grüße aus München", "Au"))
            self.assertIs(type(data["age"]), int)
        with client.session_transaction() as session:
            session["admin_uid"] = user_id
        self.assertIn("Grüße aus München", client.get(f"/admin/trees/{tree_id}").get_data(as_text=True))
        self.assertIn("metadata-test", client.get("/admin/trees?q=Au").get_data(as_text=True))
        with app.app_context():
            db.session.delete(db.session.get(Tree, tree_id))
            db.session.delete(db.session.get(User, user_id))
            db.session.commit()
