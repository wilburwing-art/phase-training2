#!/usr/bin/env bash
#
# verify_coachdb_sync.sh — guard against coach.db source↔artifact drift (audit N1).
#
# PhaseTraining/Resources/coach.db is BUILT from db/source/*.json by build_db.py.
# So rebuilding and finding a CONTENT diff means source and the shipped artifact
# have diverged — either source was edited without a rebuild, or the binary was
# hand-edited without reflecting back to source. That divergence is the footgun
# that silently re-shipped 191 pruned exercises once already; this guard makes it
# a hard CI failure instead.
#
# Why not a raw `git diff` on the binary: the SQLite on-disk format is NOT
# stable across libsqlite versions — the file header carries the writing
# library's version stamp (offsets 92–99), and page layout / freelist ordering
# can differ too. The committed artifact was written by one libsqlite; a CI
# runner's python3 links another, so a byte compare went red even when every
# table was identical (observed: a 2-byte version-stamp diff locally, larger
# layout diffs on the macos-26 runner).
#
# So compare LOGICAL content instead: a SHA-256 over each DB's `iterdump()`
# (schema + every row as SQL). iterdump is pure-Python, and both sides are
# dumped by the SAME interpreter in one run, so any format/version quirk cancels
# and only genuine data drift survives. This is the actual source↔artifact
# invariant we care about.
#
# The rebuild writes over the app's copy, so the script saves that file first.
# It goes back when the content matches, or whenever it held uncommitted
# changes. A clean file that turns out stale stays rebuilt, ready to commit.
#
# The rebuild is compared with the STAGED coach.db (the index), so a session
# can run this guard before its commit: a source edit with its rebuilt database
# staged passes, a source edit staged without the rebuild fails. In CI the index
# equals HEAD, so the check there is unchanged. The rebuild reads db/source from
# the working tree, so stage the source edits with the database.
#
# Fix when it fails:  python3 scripts/db/build_db.py  (then commit the result)
# Reconcile a binary-only edit: python3 scripts/db/extract_to_source.py first.
set -euo pipefail
cd "$(dirname "$0")/../.."

app_db=PhaseTraining/Resources/coach.db
tmp_staged=$(mktemp)
tmp_before=$(mktemp)
cp "$app_db" "$tmp_before"
was_clean=1
git diff --quiet HEAD -- "$app_db" || was_clean=0
restore=$((1 - was_clean))

cleanup() {
    if [ "$restore" -eq 1 ]; then cp "$tmp_before" "$app_db"; fi
    rm -f "$tmp_staged" "$tmp_before"
}
trap cleanup EXIT

python3 scripts/db/build_db.py >/dev/null

# db/source is JSON — deterministic, so a plain diff is the right check there.
if ! git diff --quiet -- db/source/; then
    echo "::error::db/source changed during rebuild — commit the source edits." >&2
    git --no-pager diff --stat -- db/source/ >&2
    exit 1
fi

# Logical-content digest of a SQLite file. The program is fed to `python3 -` via
# the heredoc on stdin, so the DB path is passed as an argv.
logical_digest() {  # $1 = path to a coach.db file
    python3 - "$1" <<'PY'
import sqlite3, hashlib, sys
con = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
h = hashlib.sha256()
for stmt in con.iterdump():
    h.update(stmt.encode("utf-8"))
    h.update(b"\n")
con.close()
print(h.hexdigest())
PY
}

git show :"$app_db" > "$tmp_staged"
staged_digest=$(logical_digest "$tmp_staged")
rebuilt_digest=$(logical_digest "$app_db")

if [ "$staged_digest" != "$rebuilt_digest" ]; then
    echo "::error::the staged coach.db is out of sync with db/source. Rebuild from source, then stage and commit both." >&2
    exit 1
fi

if [ "$was_clean" -eq 0 ] && [ "$(logical_digest "$tmp_before")" != "$rebuilt_digest" ]; then
    echo "::error::the uncommitted coach.db does not match db/source. It was left as it was." >&2
    exit 1
fi
restore=1

# The image folder ships whole (a folder reference in Project.yml), so a file
# for an exercise that has left the catalogue rides along in every build
# unseen: 181 photo-era thumbnails, 2 MB, found in the 2026-09-21 audit. Every
# file must belong to a catalogue id, and every `generated` row must have its
# thumbnail and hero.
python3 - <<'PY'
import sqlite3, sys
from pathlib import Path
d = Path("PhaseTraining/Resources/ExerciseImages")
con = sqlite3.connect("file:PhaseTraining/Resources/coach.db?mode=ro", uri=True)
rows = con.execute("select id, slug, image_source from exercises").fetchall()
ids = {r[0] for r in rows}
files = {p.name for p in d.iterdir() if p.suffix == ".webp"}
orphans = sorted(f for f in files if int(f.split("_")[0].split(".")[0]) not in ids)
missing = sorted(f"{slug} ({f})" for i, slug, src in rows if src == "generated"
                 for f in (f"{i}.webp", f"{i}_hero.webp") if f not in files)
if orphans:
    print(f"::error::{len(orphans)} files in ExerciseImages belong to no catalogue row: "
          f"{', '.join(orphans[:6])}{'...' if len(orphans) > 6 else ''}", file=sys.stderr)
if missing:
    print(f"::error::{len(missing)} generated rows lack a thumbnail or hero: "
          f"{', '.join(missing[:6])}{'...' if len(missing) > 6 else ''}", file=sys.stderr)
sys.exit(1 if orphans or missing else 0)
PY

echo "coach.db is in sync with db/source ✓ (compared logical content); ExerciseImages matches the catalogue ✓"
