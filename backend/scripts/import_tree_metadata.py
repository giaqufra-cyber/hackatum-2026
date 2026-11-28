"""Back up and enrich the configured SQLite database with tree metadata."""

import csv
from contextlib import closing
import os
import sqlite3
import sys
import tempfile
from pathlib import Path

from sqlalchemy.engine import make_url

BACKEND_DIR = Path(__file__).resolve().parents[1]
CSV_PATH = BACKEND_DIR / "data" / "tree_metadata.csv"
EXPECTED_ROWS = 1500
COLUMNS = {"age": "INTEGER", "introduction": "TEXT", "neighborhood": "VARCHAR(150)"}


def database_path():
    url = make_url(os.environ.get("DATABASE_URL", f"sqlite:///{BACKEND_DIR / 'trees.db'}"))
    if url.drivername not in ("sqlite", "sqlite+pysqlite") or not url.database or url.database == ":memory:" or url.query:
        raise ValueError("DATABASE_URL must point to a SQLite database file without URI options")
    path = Path(url.database)
    # Flask-SQLAlchemy resolves relative SQLite URLs against Flask's instance folder.
    if not path.is_absolute():
        path = BACKEND_DIR / "instance" / path
    if not path.is_file():
        raise ValueError(f"Database file not found: {path}")
    return path.resolve()


def read_metadata(path):
    rows = []
    seen = set()
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source)
        if reader.fieldnames != ["tree_code", "age", "introduction", "neighborhood"]:
            raise ValueError("CSV must contain tree_code, age, introduction, neighborhood in that order")
        for line, row in enumerate(reader, start=2):
            code, age = row.get("tree_code"), row.get("age")
            if not code or code != code.strip() or code in seen:
                raise ValueError(f"Invalid or duplicate tree_code at line {line}")
            if not age or not age.isascii() or not age.isdecimal() or int(age) <= 0 or int(age) > 2**63 - 1:
                raise ValueError(f"Invalid age at line {line}: {age!r}")
            if None in row or row.get("introduction") is None or row.get("neighborhood") is None:
                raise ValueError(f"Invalid CSV row at line {line}")
            if len(row["neighborhood"]) > 150:
                raise ValueError(f"Neighborhood exceeds 150 characters at line {line}")
            seen.add(code)
            rows.append((int(age), row["introduction"], row["neighborhood"], code))
    if len(rows) != EXPECTED_ROWS:
        raise ValueError(f"Expected {EXPECTED_ROWS} records, found {len(rows)}")
    return rows


def import_metadata(path, csv_path=CSV_PATH):
    rows = read_metadata(csv_path)
    # mode=rw prevents accidentally creating a new database if the file disappears.
    with closing(sqlite3.connect(path.as_uri() + "?mode=rw", uri=True)) as connection:
        with tempfile.NamedTemporaryFile(prefix=path.name + ".backup-", suffix=".sqlite", dir=path.parent,
                                         delete=False) as backup_file:
            backup_path = Path(backup_file.name)
        try:
            with closing(sqlite3.connect(backup_path)) as backup:
                connection.backup(backup)
        except Exception:
            backup_path.unlink(missing_ok=True)
            raise

        try:
            connection.execute("BEGIN IMMEDIATE")
            existing = {row[0] for row in connection.execute("SELECT tree_code FROM trees WHERE tree_code IS NOT NULL")}
            missing = [code for _, _, _, code in rows if code not in existing]
            if missing:
                raise ValueError(f"{len(missing)} CSV tree codes do not match the database (first: {missing[0]})")
            # Guard against malformed databases that have duplicate codes.
            if connection.execute("SELECT COUNT(*) FROM trees WHERE tree_code IS NOT NULL").fetchone()[0] != len(existing):
                raise ValueError("Database contains duplicate tree codes")
            columns = {row[1]: row[2].upper() for row in connection.execute("PRAGMA table_info(trees)")}
            for name, sql_type in COLUMNS.items():
                if name not in columns:
                    connection.execute(f"ALTER TABLE trees ADD COLUMN {name} {sql_type}")
                elif name == "age" and columns[name] != "INTEGER":
                    raise ValueError("Existing age column must have INTEGER type")
            connection.executemany("UPDATE trees SET age = ?, introduction = ?, neighborhood = ? WHERE tree_code = ?", rows)
            connection.commit()
        except Exception:
            connection.rollback()
            raise
    return len(rows), backup_path


def main():
    try:
        count, backup = import_metadata(database_path())
    except (OSError, ValueError, sqlite3.Error) as exc:
        print(f"Import failed: {exc}", file=sys.stderr)
        return 1
    print(f"Imported metadata for {count} trees. Backup: {backup}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
