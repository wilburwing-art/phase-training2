#!/usr/bin/env python3
"""Give fly fishing a casting-arm prehab routine for lateral elbow pain, from E3 Rehab.

Backlog 2026-11e 4.35. `audit_inherited_injury_fit.py` listed tennis-elbow (50, occasional, fly-fishing row:
"Lateral elbow from casting.") as uncovered for fly-fishing, whose only routines were the hunting base blocks 404 to
407. Those four are a written program shared with fishing-hunting, bow-hunting and backcountry-hunting, so they stay
as written and fly fishing gets a short prehab routine of its own. A prehab routine is not served as a plan day
(`readAuthoredRoutineIds` skips goal prehab); it shows in the Library under Fly Fishing.

Source: Surdyka M (Doctor of Physical Therapy; co-founder, E3 Rehab), "Tennis Elbow Rehab", E3 Rehab, 2023-09-24.
Its strengthening block, done slowly and with control, 3 times a week:
  - Wrist extension (recommended) superset with wrist flexion (optional), 2 to 3 x 8 to 15, forearm supported,
    with a dumbbell or band: Reverse Wrist Curl (17) and Wrist Curl (Dumbbell) (979).
  - Shoulder strengthening (optional), done before the wrist and forearm work, 2 to 3 x 10 to 15; banded external
    rotation is one of its five options: External Rotation (1017).
Left out: supination and pronation strengthening and grip squeezes have no catalog rows, and the source's gym grip
options (farmer's carry, suitcase carry, plate pinch) are contraindicated for tennis elbow in the catalog. The source
names no sport; serving a rehab program as prehab to an uninjured caster at the low end of its sets is ours.

Reverse Wrist Curl already holds a prehab row for tennis-elbow. Wrist Curl and External Rotation get one each.
Idempotent: an existing routine, tag or link is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

TENNIS_ELBOW = 50
FLY_FISHING = 721
ROUTINE = 578

SURDYKA = ("Surdyka M (Doctor of Physical Therapy, E3 Rehab). Tennis Elbow Rehab. E3 Rehab, 2023-09-24. "
           "Source: https://e3rehab.com/tennis-elbow-rehab/")

ROUTINE_ROW = {
    "id": ROUTINE,
    "name": "Fly Fishing: Casting Arm Elbow and Wrist Prehab",
    "slug": "fly-fishing-casting-arm-prehab",
    "description": "Shoulder external rotation, then wrist extension and flexion curls, for lateral elbow pain "
                   "from casting all day.",
    "goal": "prehab",
    "difficulty": "beginner",
    "phase": "maintenance",
    "duration_minutes": 15,
    "frequency": "3x/week",
    "environment": "home",
    "time_commitment": "15 min",
    "ideal_schedule": "after a lift day or on a rest day; skip the day before a long day on the water",
    "notes": "From a tennis elbow rehab program (Surdyka, E3 Rehab 2023): shoulder work first, then wrist "
             "extension superset with flexion, every rep slow and controlled, 3 times a week. The source names no "
             "sport and prescribes 2 to 3 sets; serving it as prehab at 2 sets (3 for wrist extension, the "
             "movement it recommends) is ours. Supination, pronation and grip squeezes are in the source but "
             "have no catalog rows.",
    "source_name": SURDYKA,
    "source_url": "https://e3rehab.com/tennis-elbow-rehab/",
    "tags": json.dumps(["prehab", "fly fishing", "elbow", "wrist", "tennis elbow"]),
    "created_at": "2026-12-09 12:00:00",
    "updated_at": "2026-12-09 12:00:00",
}

# (exercise_id, catalog name, tag note or None when the prehab tag exists, sets, reps, superset, row note)
MOVEMENTS = [
    (1017, "External Rotation",
     f"Tennis elbow prehab: banded external rotation, one of the optional shoulder strengthening options, done "
     f"before the wrist and forearm work, 2 to 3 x 10 to 15, 3 times a week. {SURDYKA}",
     2, "10-15 per arm", False,
     "Elbow tucked at your side, light band. The source puts shoulder work before the wrist curls."),
    (17, "Reverse Wrist Curl", None,
     3, "8-15", True,
     "Wrist extension, the movement the source recommends most. Forearm on your thigh or a bench, palm down. "
     "Superset with the wrist curl. Slow and controlled; keep elbow pain at a level you accept and check it the "
     "next day."),
    (979, "Wrist Curl (Dumbbell)",
     f"Tennis elbow prehab: resisted wrist flexion, optional, superset with wrist extension, 2 to 3 x 8 to 15, "
     f"3 times a week. {SURDYKA}",
     2, "8-15", True,
     "Wrist flexion. Forearm supported, palm up. Superset with the reverse wrist curl."),
]


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    names_by_id = {e["id"]: e["name"] for e in load("exercises")}
    for eid, name, *_ in MOVEMENTS:
        if names_by_id.get(eid) != name:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: id {eid} is {names_by_id.get(eid)!r}")
    if {i["id"]: i["slug"] for i in load("common_injuries")}.get(TENNIS_ELBOW) != "tennis-elbow":
        raise SystemExit("CATALOG MISMATCH, nothing written: injury 50 is not tennis-elbow")
    if {s["id"]: s["slug"] for s in load("sport_categories")}.get(FLY_FISHING) != "fly-fishing":
        raise SystemExit("CATALOG MISMATCH, nothing written: sport 721 is not fly-fishing")

    eir = load("exercise_injury_relevance")
    contra = {r["exercise_id"] for r in eir if r["injury_id"] == TENNIS_ELBOW and r["role"] == "contraindicated"}
    clash = [eid for eid, *_ in MOVEMENTS if eid in contra]
    if clash:
        raise SystemExit(f"CONTRAINDICATED, nothing written: {clash}")
    prehab = {r["exercise_id"] for r in eir if r["injury_id"] == TENNIS_ELBOW and r["role"] == "prehab"}
    tagged = 0
    for eid, name, note, *_ in MOVEMENTS:
        if eid in prehab:
            print(f"skip tag (exists): {eid} {name}")
            continue
        if note is None:
            raise SystemExit(f"{eid} {name} has no prehab row for tennis-elbow and no note to add one")
        eir.append({"exercise_id": eid, "injury_id": TENNIS_ELBOW, "role": "prehab", "notes": note})
        tagged += 1
        print(f"tagged: {eid} {name} prehab for tennis-elbow")

    routines = load("routines")
    existing = next((r for r in routines if r["id"] == ROUTINE), None)
    if existing and existing["slug"] != ROUTINE_ROW["slug"]:
        raise SystemExit(f"routine id {ROUTINE} is taken by {existing['slug']!r}, nothing written")
    added_routine = existing is None
    if added_routine:
        routines.append({k: ROUTINE_ROW.get(k) for k in routines[0]})
        print(f"routine added: {ROUTINE} {ROUTINE_ROW['name']}")

    routine_exercises = load("routine_exercises")
    present = {x["exercise_id"] for x in routine_exercises if x["routine_id"] == ROUTINE}
    next_id = max(x["id"] for x in routine_exercises) + 1
    added_rows = 0
    for position, (eid, name, _note, sets, reps, superset, row_note) in enumerate(MOVEMENTS, start=1):
        if eid in present:
            continue
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=ROUTINE, exercise_id=eid, position=position, sets=sets, reps=reps,
                    rest="30 sec", notes=row_note,
                    superset_group=1 if superset else None)
        routine_exercises.append(xrow)
        next_id += 1
        added_rows += 1

    links = load("routine_sports")
    linked = any(r["routine_id"] == ROUTINE and r["sport_id"] == FLY_FISHING for r in links)
    if not linked:
        links.append({"routine_id": ROUTINE, "sport_id": FLY_FISHING})
        print(f"linked: {ROUTINE} to fly-fishing")

    if added_routine:
        save("routines", routines)
    if added_rows:
        save("routine_exercises", routine_exercises)
    if not linked:
        save("routine_sports", links)
    if tagged:
        save("exercise_injury_relevance", eir)


if __name__ == "__main__":
    main()
