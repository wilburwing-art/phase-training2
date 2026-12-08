#!/usr/bin/env python3
"""Check each inherited routine set (tag_family_children.INHERITS) against the sport's injury rows.

For every sport in INHERITS, list its `injury_sport_prevalence` rows (its own plus its parent's, or for a family
root its own plus its children's) and report which of them no exercise in the inherited routines targets with a prehab or rehab
role in `exercise_injury_relevance`. A `contraindicated` row means the exercise loads the injured site, so it counts
against fit and is reported separately.

Read-only. Reads the built PhaseTraining/Resources/coach.db, so run build_db.py first after a source edit.
Exit code 1 when a sport has injury rows and none of them is covered, or when a sport has no injury rows to check.
"""

import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from tag_family_children import INHERITS  # noqa: E402

DB = Path(__file__).resolve().parents[2] / "PhaseTraining" / "Resources" / "coach.db"
COVER_ROLES = ("prehab", "rehab_early", "rehab_late")


def main():
    con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    q = lambda sql, *a: con.execute(sql, a).fetchall()  # noqa: E731
    sport = {slug: (sid, pid) for sid, slug, pid in q("select id, slug, parent_id from sport_categories")}
    slug_of = {sid: slug for slug, (sid, _) in sport.items()}
    failures = 0

    for slug, _inherited, item, _why in INHERITS:
        sid, pid = sport[slug]
        if pid is not None:
            related, source = [sid, pid], f"own + parent {slug_of[pid]}"
        else:
            related, source = [sid] + [s for s, p in sport.values() if p == sid], "own + children"
        best = {}
        for iid, prev in q(f"select injury_id, prevalence from injury_sport_prevalence where sport_id in "
                           f"({','.join('?' * len(related))})", *related):
            rank = ("common", "occasional", "rare").index(prev)
            best[iid] = min(best.get(iid, rank), rank)
        injuries = [(i, ("common", "occasional", "rare")[r]) for i, r in best.items()]

        # Every routine the sport carries, so routines tagged outside INHERITS (577 on the tennis sports) count.
        rids = tuple(r for (r,) in q("select routine_id from routine_sports where sport_id=? order by 1", sid))
        marks = ",".join("?" * len(rids))
        rows = q(f"""select eir.injury_id, eir.role, e.name from routine_exercises re
                     join exercise_injury_relevance eir on eir.exercise_id = re.exercise_id
                     join exercises e on e.id = re.exercise_id
                     where re.routine_id in ({marks})""", *rids)
        covered = {i for i, role, _ in rows if role in COVER_ROLES}
        contra = {}
        for i, role, name in rows:
            if role == "contraindicated":
                contra.setdefault(i, set()).add(name)

        names = dict(q("select id, slug from common_injuries"))
        print(f"{item} {slug} ({source}, routines {list(rids)})")
        if not injuries:
            print("   !! no injury rows on the sport or its family: fit cannot be checked")
            failures += 1
            continue
        hit = 0
        for iid, prev in sorted(injuries, key=lambda r: ("common", "occasional", "rare").index(r[1])):
            ok = iid in covered
            hit += ok
            c = contra.get(iid, set())
            print(f"   {'ok' if ok else '--'} {names[iid]} ({prev})"
                  + (f"  contraindicated in {len(c)} served exercises" if c else ""))
        if hit == 0:
            print("   !! no injury row is covered by a prehab or rehab exercise")
            failures += 1
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
