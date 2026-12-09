#!/usr/bin/env python3
"""Give the cycling set knee prehab for patellofemoral pain: hip and step-down work in routine 21.

Backlog 2026-11e 4.22. The routines e-bike-road-gravel inherits from cycling (20, 21, 24) covered IT band syndrome
but not patellofemoral pain (PFPS), a common cycling row. Anterior knee pain and PFPS are among the most common
overuse injuries in cyclists (Asplund and St Pierre, Phys Sportsmed 2004). The movements go into 21 "Cyclist
Glute + Hamstring Prehab", a home routine the cycling sports already carry.

Source for movements and doses: Ferber, Bolgla, Earl-Boehm, Emery, Hamstra-Wright, J Athl Train 2015, a
multicenter randomised trial in 199 recreationally active adults with PFPS. Six weeks, at least 6 days a week.
Both arms cut worst pain (VAS 5.12 to 1.96 cm hip and core, 4.96 to 1.99 cm knee) and 80.2% against 77% met the
success threshold; the hip and core arm resolved pain a week earlier (week 3 against week 4). The trial did not
report participants' sports.

- Side-Lying Hip Abduction (1200), 3 x 10 per side: Table 3 hip abduction, weeks 1 to 3, done with a band
  standing. The program started non-weight-bearing, so side-lying is the catalog stand-in.
- Clamshell (1199), 3 x 10 per side: Table 3 hip external rotator, weeks 1 to 6, done with a band standing or
  seated. Clamshell is the side-lying external rotation stand-in.
- Lateral Step-Down (Eccentric) (361), 3 x 10 per side: Table 4 knee protocol week 4, a 4 inch step; weeks 5
  and 6 move to 3 x 15 off a 6 to 10 inch step.

Left out: hip internal rotation and 45 degree hip extension have no catalog row with a PFPS tag, and the balance
pad work is not knee prehab for this set. Chondromalacia and Baker's cyst stay uncovered (occasional and rare rows).

Idempotent: a movement already in its routine is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

FERBER = ("Ferber R (PhD, ATC, University of Calgary), Bolgla L (PhD, PT, ATC), Earl-Boehm JE (PhD, ATC), Emery C "
          "(PhD, BScPT), Hamstra-Wright K (PhD, ATC). Strengthening of the hip and core versus knee muscles for the "
          "treatment of patellofemoral pain: a multicenter randomized controlled trial. J Athl Train "
          "2015;50(4):366-377, doi 10.4085/1062-6050-49.3.70")
FERBER_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC4560005/"
ASPLUND = ("Asplund C, St Pierre P. Knee pain and bicycling: fitting concepts for clinicians. Phys Sportsmed "
           "2004;32(4):23-30, doi 10.3810/psm.2004.04.201")

ROUTINE_ID = 21
ADDITIONS = [
    {
        "exercise_id": 1200, "name": "Side-Lying Hip Abduction",
        "sets": 3, "reps": "10 per side", "rest": "30 sec", "rpe": None, "minutes": 4,
        "notes": ("PFPS hip abduction. Lift the top leg slightly behind the body, toes forward. Pick a band or "
                  "ankle weight that makes the last 3 reps hard with good form."),
    },
    {
        "exercise_id": 1199, "name": "Clamshell",
        "sets": 3, "reps": "10 per side", "rest": "30 sec", "rpe": None, "minutes": 4,
        "notes": ("PFPS hip external rotation. Band above the knees, feet together, open the top knee without "
                  "rolling the pelvis back. The last 3 reps should be hard."),
    },
    {
        "exercise_id": 361, "name": "Lateral Step-Down (Eccentric)",
        "sets": 3, "reps": "10 per side", "rest": "45 sec", "rpe": None, "minutes": 5,
        "notes": ("PFPS knee control. Start on a 4 inch step and lower the free heel to the floor, knee over the "
                  "second toe. After two weeks pain-free, move to 3 x 15 off a 6 to 10 inch step."),
    },
]
NOTES_ADDENDUM = (" Patellofemoral pain work is added: side-lying hip abduction and clamshells from the hip and core "
                  "arm, lateral step-downs from the knee arm of a randomised trial in 199 adults with PFPS (Ferber "
                  "et al., J Athl Train 2015: worst pain 5.1 to 2.0 cm on both arms). The trial used standing band "
                  "versions of the hip moves; side-lying versions stand in. PFPS is among the most common overuse "
                  "injuries in cyclists (Asplund and St Pierre, Phys Sportsmed 2004).")
BLOCK = "patellofemoral pain prehab"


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
    next_id = max(x["id"] for x in routine_exercises) + 1
    added = 0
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
        added += 1
        routine["duration_minutes"] += a["minutes"]
        print(f"movement added: {ROUTINE_ID} {a['exercise_id']} {a['name']}")

    if added:
        routine["notes"] = ((routine["notes"] or "") + NOTES_ADDENDUM).strip()
        source = f"{FERBER}; {ASPLUND} ({BLOCK})"
        routine["source_name"] = f"{routine['source_name']}; {source}" if routine["source_name"] else source
        if not routine["source_url"]:
            routine["source_url"] = FERBER_URL
        routine["time_commitment"] = f'{routine["duration_minutes"]} min'

    save("routines", routines)
    save("routine_exercises", routine_exercises)


if __name__ == "__main__":
    main()
