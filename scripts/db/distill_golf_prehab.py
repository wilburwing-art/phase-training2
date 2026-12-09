#!/usr/bin/env python3
"""Give the golf set golfer's elbow and low back prehab.

Backlog 2026-11e 4.21. The golf routines (50, 51, 53, 54, 65), which golf and its children carry, covered tennis
elbow and the disc rows but not two common golf injury rows: golfer's elbow and lumbar strain. All three movements
go into 53, the golf prehab routine (maintenance phase, home, 3x/week), so they reach a golfer in season too. 53
is renamed to name the low back; its slug stays.

- Seated Palms Up Wrist Curl (1073), 3 x 15, lower over about 5 s, 60 s rest. Source: Tyler, Nicholas, Schmitt,
  Mullaney, Hogan (Nicholas Institute of Sports Medicine and Athletic Trauma), Int J Sports Phys Ther 2014, an
  eccentric wrist flexor exercise (FlexBar "Reverse Tyler Twist") at 3 x 15 daily for about 6 weeks in 20
  patients with medial epicondylosis, 14 of them from golf. DASH 34.7 to 7.9 (p < .001); no control group. The
  catalog has no FlexBar row, so the dumbbell palms-up curl with a slow lowering stands in. The paper's dose is
  rehab; as prehab it is served at the routine's 3x/week.
- Bird Dog (1201) and Side Plank (132). Source: Finn (MSPT, CSCS, Par4Success Golf Performance Center), Sports
  Health 2013, rehabilitation of low back pain in golfers, which names the bird dog for the spinal extensors and
  the side plank for quadratus lumborum weakness in its core progression. Finn prints no doses: sets, reps and
  holds are ours.

Left out: oblique strain. No catalog exercise carries a prehab or rehab row for it, and Finn names the obliques
only as swing muscles. That is a separate backlog item.

Idempotent: a movement already in its routine is skipped, and the rename only runs while the old name stands.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

ROUTINE_ID = 53
OLD_NAME = "Golfer Elbow + Shoulder Prehab"
NEW_NAME = "Golfer Elbow, Shoulder + Low Back Prehab"
NEW_DESCRIPTION = "Specific prehab for lead-shoulder impingement, medial/lateral epicondylitis and low back strain."

TYLER = ("Tyler TF, Nicholas SJ, Schmitt BM, Mullaney M, Hogan DE (Nicholas Institute of Sports Medicine and "
         "Athletic Trauma, New York). Clinical outcomes of the addition of eccentrics for rehabilitation of "
         "previously failed treatments of golfers elbow. Int J Sports Phys Ther 2014;9(3):365-370")
TYLER_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC4060314/"
FINN = ("Finn C (MSPT, CSCS, Par4Success Golf Performance Center, Durham NC). Rehabilitation of Low Back Pain in "
        "Golfers: From Diagnosis to Return to Sport. Sports Health 2013;5(4):313-319, doi 10.1177/1941738113479893")

ADDITIONS = [
    {
        "exercise_id": 1073,
        "name": "Seated Palms Up Wrist Curl (Dumbbell)",
        "sets": 3, "reps": "15", "rest": "60 sec", "rpe": None,
        "notes": ("Golfer's elbow. Forearm on your thigh, palm up. Lift with the help of the other hand, then "
                  "lower the weight on its own over about 5 seconds. Start light; go up a weight once the set "
                  "is pain-free."),
        "minutes": 5,
        "addendum": (" The palms-up wrist curl with a slow lowering is for golfer's elbow: an eccentric wrist "
                     "flexor exercise at 3 x 15 helped 20 patients with medial epicondylosis, 14 of them from "
                     "golf (Tyler et al., IJSPT 2014; no control group)."),
        "source": f"{TYLER} (eccentric wrist flexor)",
    },
    {
        "exercise_id": 1201,
        "name": "Bird Dog",
        "sets": 2, "reps": "8 per side, 5 sec hold", "rest": "30 sec", "rpe": None,
        "notes": "Low back. Reach the opposite arm and leg long without letting the low back sag or twist.",
        "minutes": 3,
        "addendum": None,
        "source": None,
    },
    {
        "exercise_id": 132,
        "name": "Side Plank",
        "sets": 2, "reps": "20 sec per side", "rest": "30 sec", "rpe": None,
        "notes": "Low back. Straight line from head to feet. Drop to the knees if the hips sag.",
        "minutes": 3,
        "addendum": (" The bird dog and side plank are for the low back, from a golf low back pain program that "
                     "names them in its core progression (Finn, Sports Health 2013). Its sets and holds are not "
                     "printed; ours are."),
        "source": f"{FINN} (bird dog, side plank)",
    },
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

    names_by_id = {e["id"]: e["name"] for e in exercises}
    bad = [(a["exercise_id"], a["name"], names_by_id.get(a["exercise_id"])) for a in ADDITIONS
           if names_by_id.get(a["exercise_id"]) != a["name"]]
    if bad:
        print("CATALOG MISMATCH, nothing written:")
        for i, expected, actual in bad:
            print(f"  id {i}: expected {expected!r}, catalog has {actual!r}")
        raise SystemExit(1)

    routine = next(r for r in routines if r["id"] == ROUTINE_ID)
    if routine["name"] == OLD_NAME:
        routine["name"] = NEW_NAME
        routine["description"] = NEW_DESCRIPTION
        print(f"renamed: {ROUTINE_ID} {NEW_NAME}")

    next_id = max(x["id"] for x in routine_exercises) + 1
    for a in ADDITIONS:
        rows = [x for x in routine_exercises if x["routine_id"] == ROUTINE_ID]
        if a["exercise_id"] in {x["exercise_id"] for x in rows}:
            print(f"skip movement (exists): {ROUTINE_ID} {a['exercise_id']} {a['name']}")
            continue
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=ROUTINE_ID, exercise_id=a["exercise_id"],
                    position=max(x["position"] for x in rows) + 1, sets=a["sets"], reps=a["reps"],
                    rest=a["rest"], rpe=a["rpe"], notes=a["notes"])
        routine_exercises.append(xrow)
        next_id += 1
        print(f"movement added: {ROUTINE_ID} {a['exercise_id']} {a['name']}")

        if a["addendum"]:
            routine["notes"] = ((routine["notes"] or "") + a["addendum"]).strip()
        if a["source"]:
            routine["source_name"] = (f"{routine['source_name']}; {a['source']}" if routine["source_name"]
                                      else a["source"])
            if not routine["source_url"]:
                routine["source_url"] = TYLER_URL
        routine["duration_minutes"] += a["minutes"]
        routine["time_commitment"] = f'{routine["duration_minutes"]} min'

    save("routines", routines)
    save("routine_exercises", routine_exercises)


if __name__ == "__main__":
    main()
