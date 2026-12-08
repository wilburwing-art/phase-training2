#!/usr/bin/env python3
"""Give the archery and shotgun set shoulder prehab from a lower trapezius trial in elite archers.

Backlog 2026-11e 4.19. The two routines archery-shooting and sporting-clays carry (570, 571) held no prehab or
rehab exercise for rotator cuff injury or shoulder impingement.

Source at the Phase 4 standard: Kim, Kim and You (Korea National Sport University), Korean J Sports Med 2020,
a controlled trial in 31 elite archers stratified by sex and career length. Eight weeks of lower trapezius
strengthening, 3x/week: prone Y-raise, prone T-raise, modified prone cobra and prone 90/90 external rotation
(L-ER), progressing from 2 x 15-20 at 50-60% 1RM (weeks 1-2) to 2, 3, then 4 x 8-12 at 60-70% 1RM. Shoulder
pain (NPRS) fell from 4.56 to 2.88 against 3.20 to 3.67 in controls (interaction p=0.002); WOSI improved
(p=0.013). Injury incidence was not measured, and archery score did not change.

Mapping: Prone Y-T-W-L Complex (427) holds three of the four positions (Y, T and the L external rotation). The
modified prone cobra has no catalog row and is left out. 427 goes at the end of both study blocks, and it gets
prehab rows for rotator cuff injury (10) and shoulder impingement (11) citing the trial.

Idempotent: a movement already in its routine, or an injury row already present, is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

KIM = ("Kim E, Kim J, You J (Department of Physical Education, Korea National Sport University). Effects of "
       "Lower Trapezius Strengthening Exercise on Shoulder Pain, Function and Archery Performance in Elite "
       "Archers. Korean J Sports Med 2020;38(3):171-181")
KIM_URL = "https://doi.org/10.5763/kjsm.2020.38.3.171"
EXERCISE_ID = 427
EXERCISE_NAME = "Prone Y-T-W-L Complex"

PROTOCOL = ("Note: lower trapezius block from Kim et al., 2020: prone Y-raise, T-raise and 90/90 external "
            "rotation (the L); skip the W if short on time. The trial also used a modified prone cobra, which "
            "has no row here. Three times a week for eight weeks, light enough to hold the shoulder blade down "
            "and back on every rep.")

ADDITIONS = [
    {
        "routine_id": 570, "sets": 3, "reps": "8-12",
        "notes": "Effort: controlled, 60 to 70% of max. " + PROTOCOL + " 3 x 8-12 is the trial's weeks 5-6 dose.",
    },
    {
        "routine_id": 571, "sets": 2, "reps": "15-20",
        "notes": "Effort: light, 50 to 60% of max. " + PROTOCOL + " 2 x 15-20 is the trial's weeks 1-2 dose.",
    },
]
MINUTES = 5
NOTES_ADDENDUM = (" Prone Y-T-W-L is added from Kim et al., Korean J Sports Med 2020: eight weeks of lower "
                  "trapezius strengthening cut shoulder pain in elite archers (NPRS 4.56 to 2.88, controls "
                  "unchanged). Injury incidence was not measured.")

INJURY_ROWS = [
    {"exercise_id": EXERCISE_ID, "injury_id": 10, "role": "prehab",
     "notes": ("Prone 90/90 external rotation and Y/T raises, the lower trapezius programme that cut shoulder "
               "pain in elite archers (Kim et al., Korean J Sports Med 2020). Source: " + KIM_URL)},
    {"exercise_id": EXERCISE_ID, "injury_id": 11, "role": "prehab",
     "notes": ("Lowers the upper/lower trapezius activation ratio and scapular elevation in elite archers, with "
               "less shoulder pain after eight weeks (Kim et al., Korean J Sports Med 2020). Source: " + KIM_URL)},
]


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    exercises = load("exercises")
    routines = load("routines")
    routine_exercises = load("routine_exercises")
    relevance = load("exercise_injury_relevance")

    actual = next((e["name"] for e in exercises if e["id"] == EXERCISE_ID), None)
    if actual != EXERCISE_NAME:
        raise SystemExit(f"CATALOG MISMATCH, nothing written: id {EXERCISE_ID} is {actual!r}")

    next_id = max(x["id"] for x in routine_exercises) + 1
    for a in ADDITIONS:
        rid = a["routine_id"]
        routine = next(r for r in routines if r["id"] == rid)
        rows = [x for x in routine_exercises if x["routine_id"] == rid]
        if EXERCISE_ID in {x["exercise_id"] for x in rows}:
            print(f"skip movement (exists): {rid} {EXERCISE_ID}")
            continue
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=rid, exercise_id=EXERCISE_ID,
                    position=max(x["position"] for x in rows) + 1, sets=a["sets"], reps=a["reps"],
                    rest="60 sec", notes=a["notes"])
        routine_exercises.append(xrow)
        next_id += 1
        print(f"movement added: {rid} {EXERCISE_ID} {EXERCISE_NAME}")

        routine["notes"] = ((routine["notes"] or "") + NOTES_ADDENDUM).strip()
        source = f"{KIM} (lower trapezius block)"
        routine["source_name"] = f"{routine['source_name']}; {source}" if routine["source_name"] else source
        routine["duration_minutes"] += MINUTES
        routine["time_commitment"] = f'{routine["duration_minutes"]} min'

    have = {(r["exercise_id"], r["injury_id"]) for r in relevance}
    for row in INJURY_ROWS:
        if (row["exercise_id"], row["injury_id"]) in have:
            print(f"skip injury row (exists): {row['exercise_id']} {row['injury_id']}")
            continue
        relevance.append(row)
        print(f"injury row added: {row['exercise_id']} {row['injury_id']} {row['role']}")

    save("routines", routines)
    save("routine_exercises", routine_exercises)
    save("exercise_injury_relevance", relevance)


if __name__ == "__main__":
    main()
