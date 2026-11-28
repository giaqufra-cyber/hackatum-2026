"""Isolate tests before importing the application or touching the database."""
import os
import sys
import tempfile
from pathlib import Path

if "app" in sys.modules:
    raise RuntimeError("Tests must run in a fresh process before the application is imported")

_temp = tempfile.TemporaryDirectory()
DATABASE_PATH = Path(_temp.name) / "test.db"
os.environ["DATABASE_URL"] = "sqlite:///" + str(DATABASE_PATH)


def assert_test_database(db):
    if db.engine.url.database != str(DATABASE_PATH):
        raise RuntimeError("Refusing to modify a database outside the isolated test database")
