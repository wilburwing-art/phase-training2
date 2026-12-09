#!/usr/bin/env python3
"""Put back routine rows the 2026-05 exercise prunes deleted, then renumber every routine 1..n.

Backlog 2026-11e 4.25. Two commits dropped routine rows along with their exercises:
- 5322143 (2026-05-18) pruned 233 media-less exercises: 1200 routine rows down to 1003.
- 9796d25 (2026-06-04) regenerated db/source from the pruned artifact: 1003 rows down to 337.
Each left a hole at the dropped row's position, so 105 routines held positions other than 1..n.

The routine rows as authored are read from 528e96b, the first commit with db/source. A lost row comes
back only when its exercise has a catalog row today: the same name, or one of the equivalents in
EQUIVALENT below (same movement, reviewed by hand). The rest name exercises the prune removed with no
replacement; the backlog item records them. A row whose exercise the routine already lists is skipped.

Idempotent: a restored row keeps its 528e96b row id, and a row id already present is skipped.
"""

import json
import re
import subprocess
from collections import defaultdict
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"
AUTHORED_AT = "528e96b"

# Old exercise name -> current exercise id, for a lost row whose old name has no exact match.
EQUIVALENT = {
    "American Kettlebell Swing": 61,            # Kettlebell Swing
    "Banded Shoulder External Rotation": 1017,  # External Rotation
    "Banded 90-90 External Rotation": 1017,
    "Face Pull with External Rotation": 24,     # Face Pull (Cable or Band)
    "Jumping Jacks (Warm-up)": 1035,            # Jumping Jack
    "Nordic Curl (Assisted/Regression)": 102,   # Nordic Hamstring Curl
    "Pilates Hundred": 788,                     # Pilates Hundred (Classic)
    "Thruster": 1097,                           # Thruster (Barbell)
    "Wall Scap Angel": 398,                     # Scapular Wall Slide
    "Wrestler Bridge (Neck Bridge Warmup)": 121,  # Neck Bridge (Wrestler's Bridge)
    "Skater Jump (Lateral Bound)": 329,         # Lateral Bound to Stick
}


def git_json(path):
    return json.loads(subprocess.check_output(["git", "show", f"{AUTHORED_AT}:{path}"], cwd=REPO_ROOT))


def norm(s):
    return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()


def no_dashes(text):
    if not isinstance(text, str):
        return text
    return re.sub("\\s*[\u2014\u2013]\\s*", ", ", text)


def main():
    rows_path = SOURCE / "routine_exercises.json"
    rows = json.loads(rows_path.read_text())
    phase = {r["id"]: r.get("phase") for r in json.loads((SOURCE / "routines.json").read_text())}
    current = {e["id"]: e["name"] for e in json.loads((SOURCE / "exercises.json").read_text())}
    by_name = {norm(n): i for i, n in current.items()}
    for a in json.loads((SOURCE / "exercise_aliases.json").read_text()):
        by_name.setdefault(norm(a["alias"]), a["exercise_id"])
    old_names = {e["id"]: e["name"] for e in git_json("db/source/exercises.json")}
    old_rows = git_json("db/source/routine_exercises.json")

    by_routine = defaultdict(list)
    for r in rows:
        by_routine[r["routine_id"]].append(r)
    present_ids = {r["id"] for r in rows}
    template = list(rows[0].keys())

    broken = {rid for rid, rs in by_routine.items()
              if sorted(r["position"] for r in rs) != list(range(1, len(rs) + 1))}

    restored, unmatched = [], []
    for o in old_rows:
        rid = o["routine_id"]
        if rid not in broken or o["id"] in present_ids:
            continue
        name = old_names.get(o["exercise_id"], "")
        ex = EQUIVALENT.get(name) or by_name.get(norm(name))
        if ex is None:
            unmatched.append((rid, name))
            continue
        listed = {r["exercise_id"] for r in by_routine[rid]}
        if ex in listed and phase.get(rid) != "recovery":
            continue
        row = {k: None for k in template}
        row.update({k: o.get(k) for k in template if k in o})
        row["exercise_id"] = ex
        row["notes"] = no_dashes(o.get("notes"))
        row["reps"] = no_dashes(o.get("reps"))
        by_routine[rid].append(row)
        restored.append((rid, row["position"], current[ex]))

    renumbered = 0
    for rid, rs in by_routine.items():
        rs.sort(key=lambda r: (r["position"], r["id"]))
        for i, r in enumerate(rs, 1):
            if r["position"] != i:
                r["position"] = i
                renumbered += 1

    out = sorted((r for rs in by_routine.values() for r in rs), key=lambda r: r["id"])
    rows_path.write_text(json.dumps(out, indent=2, ensure_ascii=False) + "\n")

    print(f"restored {len(restored)} row(s) into {len({r[0] for r in restored})} routine(s)")
    for rid, pos, name in restored:
        print(f"  routine {rid} position {pos}: {name}")
    print(f"not restorable: {len(unmatched)} row(s), exercise pruned with no catalog equivalent")
    print(f"renumbered {renumbered} row position(s)")


if __name__ == "__main__":
    main()
