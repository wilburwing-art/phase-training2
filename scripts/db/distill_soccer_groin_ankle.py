#!/usr/bin/env python3
"""Give the soccer set groin and ankle prehab from two football injury prevention trials.

Backlog 2026-11e 4.18. The ten routines soccer and soccer-recreational carry held no prehab or rehab exercise
for adductor strain, groin pull or lateral ankle sprain. Both sources meet the Phase 4 standard: named authors
with affiliations, named journals.

- Copenhagen Adductor Lift (237) goes into 235 "Soccer ACL + Adductor Prehab Protocol", whose description
  already names the Copenhagen lift. Source: Harøy et al., BJSM 2019, the Adductor Strengthening Programme.
  The abstract prints the exercise (Copenhagen adduction in three progression levels) and the frequency
  (3x/week preseason, 1x/week in season). The full text is paywalled, so sets and reps are ours.
- Lateral Bound to Stick (329) goes into 101 "Pre-Game Warmup (FIFA 11+ style)" as the FIFA 11+ Part 2
  jumping exercise at level 2 (lateral jumps), 2 x 30 s, from Soligard et al., BMJ 2008, Table 1.

Left out, with no source at the standard after one search pass: quad strain (the reverse Nordic curl has a
registered soccer trial, NCT04674072, with no published result) and turf toe (football sources name
footwear and rehab exercises, no prevention exercise). MCL sprain has no tagged exercise; that is 4.23.

Idempotent: a movement already in its routine is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

HAROY = ("Harøy J, Clarsen B, Wiger EG, Øyen MG, Serner A, Thorborg K, Hölmich P, Andersen TE, Bahr R "
         "(Oslo Sports Trauma Research Center, Norwegian School of Sport Sciences; Sports Orthopedic Research "
         "Center Copenhagen). The Adductor Strengthening Programme prevents groin problems among male football "
         "players: a cluster-randomised controlled trial. Br J Sports Med 2019;53(3):150-157")
HAROY_URL = "https://doi.org/10.1136/bjsports-2017-098937"
SOLIGARD = ("Soligard T, Myklebust G, Steffen K, Holme I, Silvers H, Bizzini M, Junge A, Dvorak J, Bahr R, "
            "Andersen TE (Oslo Sports Trauma Research Center; Santa Monica Orthopaedic and Sports Medicine "
            "Research Foundation; FIFA Medical Assessment and Research Centre). Comprehensive warm-up programme "
            "to prevent injuries in young female footballers: cluster randomised controlled trial. "
            "BMJ 2008;337:a2469, Table 1")
SOLIGARD_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC2600961/"

ADDITIONS = [
    {
        "routine_id": 235,
        "exercise_id": 237,
        "name": "Copenhagen Adductor Lift (Dynamic)",
        "sets": 1, "reps": "6 per side", "rest": "60 sec", "rpe": "5-7",
        "notes": ("Effort: slow and controlled, squeeze hard. Note: the Adductor Strengthening Programme, one "
                  "Copenhagen adduction exercise in three levels: side-lying adduction, short lever (knee on the "
                  "bench), long lever (ankle on the bench). Three times a week in preseason, once a week in "
                  "season. Sets and reps are ours; build reps over the preseason before moving up a level."),
        "minutes": 5,
        "notes_addendum": (" The Copenhagen lift is added from Harøy et al., BJSM 2019: semiprofessional teams "
                           "doing the Adductor Strengthening Programme reported 41% lower odds of groin problems "
                           "(OR 0.59). The trial prints the exercise and frequency; the doses are ours."),
        "source_name": HAROY, "source_url": HAROY_URL, "block": "Copenhagen block",
    },
    {
        "routine_id": 101,
        "exercise_id": 329,
        "name": "Lateral Bound to Stick",
        "sets": 2, "reps": None, "duration": "30 sec", "rest": "30 sec", "rpe": None,
        "notes": ("Effort: land softly on one leg, knee over toes. Note: FIFA 11+ Part 2 jumping, level 2 "
                  "(lateral jumps), 2 x 30 s. Hold each landing before the next jump."),
        "minutes": 2,
        "notes_addendum": (" Lateral jumps are added from the FIFA 11+ dose table (Soligard et al., BMJ 2008, "
                           "Table 1), Part 2 jumping at level 2. The trial found 32% fewer injuries overall; its "
                           "ankle result alone did not reach significance (RR 0.81)."),
        "source_name": SOLIGARD, "source_url": SOLIGARD_URL, "block": "lateral jumps",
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

    next_id = max(x["id"] for x in routine_exercises) + 1
    for a in ADDITIONS:
        rid = a["routine_id"]
        routine = next(r for r in routines if r["id"] == rid)
        rows = [x for x in routine_exercises if x["routine_id"] == rid]
        if a["exercise_id"] in {x["exercise_id"] for x in rows}:
            print(f"skip movement (exists): {rid} {a['exercise_id']} {a['name']}")
            continue
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=rid, exercise_id=a["exercise_id"],
                    position=max(x["position"] for x in rows) + 1, sets=a["sets"], reps=a["reps"],
                    duration=a.get("duration"), rest=a["rest"], rpe=a["rpe"], notes=a["notes"])
        routine_exercises.append(xrow)
        next_id += 1
        print(f"movement added: {rid} {a['exercise_id']} {a['name']}")

        routine["notes"] = ((routine["notes"] or "") + a["notes_addendum"]).strip()
        source = f"{a['source_name']} ({a['block']})"
        routine["source_name"] = f"{routine['source_name']}; {source}" if routine["source_name"] else source
        if not routine["source_url"]:
            routine["source_url"] = a["source_url"]
        routine["duration_minutes"] += a["minutes"]
        routine["time_commitment"] = f'{routine["duration_minutes"]} min'

    save("routines", routines)
    save("routine_exercises", routine_exercises)


if __name__ == "__main__":
    main()
