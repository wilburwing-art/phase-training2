#!/usr/bin/env python3
"""Export PhaseTraining/Resources/coach.db into db/source/*.json.

The normal workflow runs the other way: edit JSON, run build_db.py, commit the
JSON and the regenerated coach.db. This script recovers an edit made to the
binary alone (verify_coachdb_sync.sh points here), so its diff has to show
that edit and nothing else.

A table's file is rewritten only when its rows differ from the file on disk.
Rows keep the order the file already has, matched by the table's primary key;
an unchanged row keeps its exact text and key order, and a new row goes at the
end. The file's layout (indented, or one row per line like the slot files) is
kept. With no file on disk the rows come out in the database's order, which is
the order build_db.py inserted them.

The schema is rewritten only when its statements differ, compared through
SQLite, so the comment lines between statements in _schema.sql survive.

JSON-array text columns (cues, season_emphasis, etc.) get deserialized into
real lists for clean diffs.
"""

import json
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_db import JSON_ARRAY_COLUMNS, TABLES  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIR = REPO_ROOT / "db" / "source"
SCHEMA_FILE = SOURCE_DIR / "_schema.sql"
DB_PATH = REPO_ROOT / "PhaseTraining" / "Resources" / "coach.db"


def indented(rows):
    return json.dumps(rows, indent=2, ensure_ascii=False) + "\n"


def one_per_line(rows):
    if not rows:
        return "[]\n"
    lines = ",\n".join("  " + json.dumps(r, ensure_ascii=False) for r in rows)
    return "[\n" + lines + "\n]\n"


LAYOUTS = [indented, one_per_line]


def schema_statements(conn):
    kept = set(TABLES)
    return sorted((t, n, s) for t, n, tbl, s in conn.execute(
        "SELECT type, name, tbl_name, sql FROM sqlite_master "
        "WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%'") if tbl in kept)


def primary_key(conn, table):
    cols = [(r[5], r[1]) for r in conn.execute(f"PRAGMA table_info({table})") if r[5]]
    return [name for _, name in sorted(cols)]


def merged(db_rows, disk_rows, key):
    """db_rows in the order disk_rows already has, reusing each unchanged
    disk row and the disk key order for a changed one."""
    def k(row):
        return tuple(row.get(c) for c in key)
    by_key = {k(r): r for r in db_rows}
    out = []
    for old in disk_rows:
        new = by_key.pop(k(old), None)
        if new is None:
            continue
        if new == old:
            out.append(old)
        else:
            order = [c for c in old if c in new] + [c for c in new if c not in old]
            out.append({c: new[c] for c in order})
    return out + list(by_key.values())


def extract():
    if not DB_PATH.exists():
        sys.exit(f"missing bundled DB: {DB_PATH}")
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    present = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
    missing = [t for t in TABLES if t not in present]
    if missing:
        sys.exit(f"tables not in {DB_PATH.name}: {', '.join(missing)}")
    no_key = [t for t in TABLES if not primary_key(conn, t)]
    if no_key:
        sys.exit(f"no primary key to match rows by: {', '.join(no_key)}")

    SOURCE_DIR.mkdir(parents=True, exist_ok=True)

    # 1. Schema, only when a statement differs from the file's.
    wanted = schema_statements(conn)
    on_disk = None
    if SCHEMA_FILE.exists():
        scratch = sqlite3.connect(":memory:")
        try:
            scratch.executescript(SCHEMA_FILE.read_text())
            on_disk = schema_statements(scratch)
        except sqlite3.Error:
            pass
        scratch.close()
    if on_disk == wanted:
        print(f"  same     schema {SCHEMA_FILE.relative_to(REPO_ROOT)}")
    else:
        SCHEMA_FILE.write_text("\n\n".join(s + ";" for _, _, s in sorted(
            wanted, key=lambda r: (r[0] != "table", r[0], r[1]))) + "\n")
        print(f"  wrote    schema {SCHEMA_FILE.relative_to(REPO_ROOT)}")

    # 2. Rows, one file per table, only when they differ.
    for table in TABLES:
        rows = [dict(row) for row in conn.execute(f"SELECT * FROM {table}")]
        for row in rows:
            for col in list(row.keys()):
                if (table, col) in JSON_ARRAY_COLUMNS and row[col]:
                    try:
                        row[col] = json.loads(row[col])
                    except (json.JSONDecodeError, TypeError):
                        pass  # leave as-is if not valid JSON

        path = SOURCE_DIR / f"{table}.json"
        text = path.read_text() if path.exists() else None
        disk_rows = json.loads(text) if text else []
        layout = next((f for f in LAYOUTS if text is not None and f(disk_rows) == text), indented)
        rows = merged(rows, disk_rows, primary_key(conn, table))
        if text is not None and rows == disk_rows and layout(rows) == text:
            print(f"  same     {table:<35} {len(rows):>5} rows")
            continue
        path.write_text(layout(rows))
        print(f"  wrote    {table:<35} {len(rows):>5} rows")

    conn.close()


if __name__ == "__main__":
    extract()
