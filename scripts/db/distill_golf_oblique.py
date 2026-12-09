#!/usr/bin/env python3
"""Tag oblique strain rehab on the trunk isometrics an abdominal strain program names.

Backlog 2026-11e 4.27. Oblique strain (71) is a common golf row, and golf, topgolf and the golf children carried no
prehab or rehab exercise for it: its 60 relevance rows were all `contraindicated`. The golf set already serves Side
Plank (132) and Bird Dog (1201) in routine 53 and Pallof Press (63) in 50 and 54, so this is a tag fix and no
routine changes.

Source: Tony Comella (Doctor of Physical Therapy; co-founder, E3 Rehab), "Abdominal Muscle Strain", E3 Rehab,
2022-08-14. The program names the internal and external obliques and starts with isometrics, 2 to 3 times a week,
before isotonics and then power work for rotational sports, for at least 12 weeks. Isometric doses it prints:
  - Side Plank (132): side plank progression, short side plank then side plank, 3 x 60 to 90 s per side.
  - Pallof Press (63): anti-rotation progression, half-kneeling Pallof press, 3 x 30 to 45 s per side.
  - Bird Dog (1201): anti-rotation plank progression level 1, bird dog isometric, 3 x 30 s per side.
  - Plank (1058): plank progression, kneeling or elevated plank then forearm plank, 3 x 60 s.
  - Hollow Hold (131): hollow hold progression level 5, 3 to 4 x 30 to 60 s.
All five go in as `rehab_early`. None carries a `contraindicated` row for 71.

Left out: the isotonic and power stages name cable chops and lifts, reverse crunch and rotational medicine ball
throws. Their catalog rows (115, 349, 374, 413, 429, 764, 975, 114) are contraindicated for 71, and tagging them
rehab would add to the dual tagging in 4.28. Dead Bug (1205) is not in the program.

Idempotent: an existing (exercise, injury, role) row is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

OBLIQUE = 71
CITE = ("Comella T (Doctor of Physical Therapy, E3 Rehab). Abdominal Muscle Strain. E3 Rehab, 2022-08-14. "
        "Source: https://e3rehab.com/abdominal-muscle-strain/")

TAGS = [
    (132, "Side Plank", "short side plank from the knees, then side plank, 3 x 60 to 90 s per side"),
    (63, "Pallof Press", "half-kneeling Pallof press, 3 x 30 to 45 s per side"),
    (1201, "Bird Dog", "bird dog held, 3 x 30 s per side"),
    (1058, "Plank", "kneeling or elevated plank, then forearm plank, 3 x 60 s"),
    (131, "Hollow Hold", "hollow hold once the tucked levels are easy, 3 to 4 x 30 to 60 s"),
]


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    names_by_id = {e["id"]: e["name"] for e in load("exercises")}
    for eid, name, _ in TAGS:
        if names_by_id.get(eid) != name:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: id {eid} is {names_by_id.get(eid)!r}")
    if not any(i["id"] == OBLIQUE and i["slug"] == "oblique-strain" for i in load("common_injuries")):
        raise SystemExit("CATALOG MISMATCH, nothing written: injury 71 is not oblique-strain")

    rows = load("exercise_injury_relevance")
    contra = {r["exercise_id"] for r in rows if r["injury_id"] == OBLIQUE and r["role"] == "contraindicated"}
    clash = [eid for eid, _, _ in TAGS if eid in contra]
    if clash:
        raise SystemExit(f"CONTRAINDICATED, nothing written: {clash} carry a contraindicated row for 71")

    added = 0
    for eid, name, dose in TAGS:
        if any(r["exercise_id"] == eid and r["injury_id"] == OBLIQUE and r["role"] == "rehab_early" for r in rows):
            print(f"skip (exists): {eid} {name}")
            continue
        rows.append({
            "exercise_id": eid, "injury_id": OBLIQUE, "role": "rehab_early",
            "notes": f"Oblique strain rehab: isometric stage, 2 to 3 times a week: {dose}. {CITE}",
        })
        added += 1
        print(f"tagged: {eid} {name} rehab_early for oblique-strain")
    if added:
        save("exercise_injury_relevance", rows)


if __name__ == "__main__":
    main()
