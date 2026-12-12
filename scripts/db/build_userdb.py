"""Rebuild an empty user.db from the migrations in UserDatabase.swift.

Usage: python3 scripts/db/build_userdb.py [swift_source] [output_db]
Defaults: PhaseTraining/Data/UserDatabase.swift -> build/schema/user.db

Runs every migration in order and stamps PRAGMA user_version, so the output
matches a fully migrated install with no rows. Use it to inspect the schema.
"""
import re, sqlite3, sys, os
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "PhaseTraining/Data/UserDatabase.swift")
out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "build/schema/user.db")
os.makedirs(os.path.dirname(out), exist_ok=True)
text = open(src).read()
start = text.index("private static let migrations")
body = text[start:text.index("latestSchemaVersion", start)]
# strip line comments
body = "\n".join(l.split("//")[0] if not l.strip().startswith('"') else l for l in body.splitlines())
migs = []
for m in re.finditer(r'\((\d+),\s*\[(.*?)\n\s*\]\)', body, re.S):
    v, block = int(m.group(1)), m.group(2)
    stmts = re.findall(r'"""\n(.*?)\n\s*"""|"((?:[^"\\]|\\.)*)"', block, re.S)
    stmts = [a or b for a, b in stmts]
    assert all("\\(" not in s for s in stmts), f"interpolation in v{v}"
    migs.append((v, stmts))
assert [v for v, _ in migs] == list(range(1, len(migs) + 1)), [v for v, _ in migs]
if os.path.exists(out): os.remove(out)
db = sqlite3.connect(out)
for v, stmts in migs:
    for s in stmts: db.execute(s)
    db.execute(f"PRAGMA user_version = {v}")
db.commit()
print(f"{out}: user_version {migs[-1][0]}, {sum(len(s) for _, s in migs)} statements")
