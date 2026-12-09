#!/usr/bin/env python3
"""Give the skating set wrist sprain and AC joint prehab, tagged from E3 Rehab and served in routine 537.

Backlog 2026-11e 4.34. `audit_inherited_injury_fit.py` listed wrist-sprain (52, common, skateboarding: wrist sprain
on skate falls) and ac-joint-sprain (13, occasional) as uncovered for skating-wheeled, and no catalog exercise held a
prehab or rehab row for either injury: all their relevance rows were `contraindicated`. Both injuries come from falls
(on an outstretched hand, onto the shoulder), and wrist guards and fall technique stay outside this item. This adds
the strength work.

Wrist sprain source: Surdyka M (Doctor of Physical Therapy; co-founder, E3 Rehab), "Wrist Pain Rehab", E3 Rehab,
2023-10-17. Its strengthening block supersets resisted wrist flexion and extension, 2 to 3 sets of 10 to 20 reps,
forearm supported, with a dumbbell, about two times a week.
  - Wrist Curl (Dumbbell) (979): resisted wrist flexion.
  - Reverse Wrist Curl (17): resisted wrist extension.

AC joint source: Comella T (Doctor of Physical Therapy; co-founder, E3 Rehab), "Acromioclavicular Joint Injury
Rehab", E3 Rehab, 2024-02-11. Its shoulder strengthening category names external rotation strength (band, arm
tucked, 2 to 3 sets of 10 to 15 reps) and posterior shoulder strength (As, Ts and Ys, 2 to 3 sets of 10 to 15 reps),
2 to 3 times a week.
  - External Rotation (1017): band external rotation.
  - Prone Y-T-W-L Complex (427): the As, Ts and Ys.

All four go in as `prehab`, the role for a movement that prevents the injury. None carries a `contraindicated` row
for its injury. They are added to 537 "Skateboarding: Pro Gym Circuit", a gym routine that already uses dumbbells and
cable, as a closing block of 2 sets, the low end of the printed range; the source programs are rehab programs, so
serving them as prehab to an uninjured skater is our call. Skateboarding carries 537, and through it the
skating-wheeled root.

Left out: pronation, supination and radial and ulnar deviation (Surdyka) have no catalog rows. Weight-bearing
progressions (planks, push-ups) are contraindicated for wrist sprain in the catalog.

Idempotent: an existing tag or a movement already in 537 is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

WRIST, AC = 52, 13
ROUTINE = 537

SURDYKA = ("Surdyka M (Doctor of Physical Therapy, E3 Rehab). Wrist Pain Rehab. E3 Rehab, 2023-10-17. "
           "Source: https://e3rehab.com/wrist-pain-rehab/")
COMELLA = ("Comella T (Doctor of Physical Therapy, E3 Rehab). Acromioclavicular Joint Injury Rehab. E3 Rehab, "
           "2024-02-11. Source: https://e3rehab.com/acromioclavicular-joint-injury/")

# (exercise_id, catalog name, injury_id, injury slug, tag note, sets, reps, routine row note)
ADDITIONS = [
    (979, "Wrist Curl (Dumbbell)", WRIST, "wrist-sprain",
     f"Wrist sprain prehab: resisted wrist flexion, forearm supported, superset with resisted extension, 2 to 3 x 10 "
     f"to 20, about twice a week. {SURDYKA}",
     2, "10-20", "Wrist prehab for falls. Forearm on your thigh or a bench, palm up. Superset with the reverse wrist "
     "curl. Light load, slow reps. Sets are ours, at the low end of the source's 2 to 3."),
    (17, "Reverse Wrist Curl", WRIST, "wrist-sprain",
     f"Wrist sprain prehab: resisted wrist extension, forearm supported, superset with resisted flexion, 2 to 3 x 10 "
     f"to 20, about twice a week. {SURDYKA}",
     2, "10-20", "Wrist prehab for falls. Forearm supported, palm down. Superset with the wrist curl."),
    (1017, "External Rotation", AC, "ac-joint-sprain",
     f"AC joint prehab: band external rotation with the arm tucked, 2 to 3 x 10 to 15, 2 to 3 times a week. {COMELLA}",
     2, "10-15 per arm", "Shoulder prehab for falls onto the shoulder. Elbow tucked at your side, light band. "
     "Sets are ours, at the low end of the source's 2 to 3."),
    (427, "Prone Y-T-W-L Complex", AC, "ac-joint-sprain",
     f"AC joint prehab: As, Ts and Ys lying prone or on an incline, 2 to 3 x 10 to 15, 2 to 3 times a week. {COMELLA}",
     2, "10-15", "Shoulder prehab. Lie face down on an incline bench, light or no weights."),
]
MINUTES = 8
NOTES_ADDENDUM = (" A closing prehab block is added for skate falls: wrist flexion and extension curls (Surdyka, E3 "
                  "Rehab 2023) for wrist sprain, and band external rotation and Y-T-W-L raises (Comella, E3 Rehab "
                  "2024) for AC joint sprain. Both sources are rehab programs; serving them as prehab at 2 sets is "
                  "ours.")


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    names_by_id = {e["id"]: e["name"] for e in load("exercises")}
    slugs = {i["id"]: i["slug"] for i in load("common_injuries")}
    for eid, name, iid, slug, *_ in ADDITIONS:
        if names_by_id.get(eid) != name:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: id {eid} is {names_by_id.get(eid)!r}")
        if slugs.get(iid) != slug:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: injury {iid} is {slugs.get(iid)!r}")

    eir = load("exercise_injury_relevance")
    contra = {(r["exercise_id"], r["injury_id"]) for r in eir if r["role"] == "contraindicated"}
    clash = [(eid, iid) for eid, _, iid, *_ in ADDITIONS if (eid, iid) in contra]
    if clash:
        raise SystemExit(f"CONTRAINDICATED, nothing written: {clash}")

    tagged = 0
    for eid, name, iid, slug, note, *_ in ADDITIONS:
        if any(r["exercise_id"] == eid and r["injury_id"] == iid and r["role"] == "prehab" for r in eir):
            print(f"skip tag (exists): {eid} {name}")
            continue
        eir.append({"exercise_id": eid, "injury_id": iid, "role": "prehab", "notes": note})
        tagged += 1
        print(f"tagged: {eid} {name} prehab for {slug}")

    routines = load("routines")
    routine_exercises = load("routine_exercises")
    routine = next(r for r in routines if r["id"] == ROUTINE)
    rows = [x for x in routine_exercises if x["routine_id"] == ROUTINE]
    present = {x["exercise_id"] for x in rows}
    next_id = max(x["id"] for x in routine_exercises) + 1
    position = max(x["position"] for x in rows)
    superset = max((x["superset_group"] or 0) for x in rows) + 1
    added = 0
    for eid, name, _iid, _slug, _note, sets, reps, row_note in ADDITIONS:
        if eid in present:
            print(f"skip movement (exists): {ROUTINE} {eid} {name}")
            continue
        position += 1
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=ROUTINE, exercise_id=eid, position=position, sets=sets, reps=reps,
                    rest="30 sec", notes=row_note,
                    superset_group=superset if eid in (979, 17) else None)
        routine_exercises.append(xrow)
        next_id += 1
        added += 1
        print(f"movement added: {ROUTINE} {eid} {name}")

    if added:
        routine["notes"] = ((routine["notes"] or "") + NOTES_ADDENDUM).strip()
        routine["source_name"] = (f"{routine['source_name']}; {SURDYKA} (wrist prehab); "
                                  f"{COMELLA} (shoulder prehab)")
        routine["duration_minutes"] += MINUTES
        routine["time_commitment"] = f'{routine["duration_minutes"]} min'
        save("routines", routines)
        save("routine_exercises", routine_exercises)
    if tagged:
        save("exercise_injury_relevance", eir)


if __name__ == "__main__":
    main()
