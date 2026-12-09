#!/usr/bin/env python3
"""Add an isometric quad hold for the knee to the dinghy hiking strength template.

Backlog 2026-11e 4.43. The sailing set (285, 462, 463, 541) held no exercise with a prehab or rehab row for
patellofemoral pain (pfps, 6), while 4.41 gave the sailing family a `common` pfps row. Wall Sit (125), the obvious
hiking analog, is tagged `contraindicated` for pfps, so it would not cover the row.

- Split-Stance Iso Hold (362, tagged rehab_early for 6), 3 x 30 s per side, appended to 462 "Dinghy Sailing:
  Hiking Strength Template" after the trunk work. 462 is the dinghy routine that trains the legs for hiking.
  Source: Bourgois JG, Dumortier J, Callewaert M, Celie B, Capelli C, Sjøgaard G, De Clercq D, Boone J (Ghent
  University; Ghent University Hospital; University of Verona; Norwegian School of Sport Sciences; University of
  Southern Denmark), Eur J Sport Sci 2017;17(5):611-620, doi 10.1080/17461391.2017.1300328: a systematic review of
  hiking in Olympic dinghy sailing. Hiking is a quasi-isometric bilateral knee extension with the quadriceps at
  30 to 40% of maximal voluntary contraction and peaks above 100%; maximal isometric quadriceps strength predicts
  about 60% of sailing level; the authors recommend combined strength and endurance training. The review prints no
  exercise or dose. The movement choice, the knee-pain framing and the 3 x 30 s dose are ours (the dose sits inside
  the catalog row's 20 to 30 s, 3 to 4 holds per side).

The written Brown template stays as printed; the added row and the notes say it is ours.

Idempotent: an existing movement is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

BOURGOIS = ("Bourgois JG, Dumortier J, Callewaert M, Celie B, Capelli C, Sjøgaard G, De Clercq D, Boone J (Ghent "
            "University; Ghent University Hospital; University of Verona; Norwegian School of Sport Sciences; "
            "University of Southern Denmark). Tribute to Dr Jacques Rogge: muscle activity and fatigue during hiking "
            "in Olympic dinghy sailing. Eur J Sport Sci 2017;17(5):611-620, doi 10.1080/17461391.2017.1300328")

ADDITION = {
    "routine_id": 462, "exercise_id": 362, "name": "Split-Stance Iso Hold",
    "sets": 3, "reps": "30 sec per side", "rest": "30 sec",
    "notes": ("Added for the knee after the template. Lower to about 90 degrees on the front knee and hold, torso "
              "upright. Hard but not painful. Sets and hold time are ours."),
    "minutes": 5,
    "notes_addendum": (" Added after the template: an isometric quad hold for the knee. Hiking is a sustained, "
                       "near-isometric knee extension at 30 to 40% of maximal effort, and quadriceps strength and "
                       "endurance decide how long a sailor can hold it (Bourgois et al., Eur J Sport Sci 2017). The "
                       "movement and the dose are ours."),
    "source": f"{BOURGOIS} (isometric quad hold)",
}


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    names_by_id = {e["id"]: e["name"] for e in load("exercises")}
    if names_by_id.get(ADDITION["exercise_id"]) != ADDITION["name"]:
        raise SystemExit(f"CATALOG MISMATCH, nothing written: id {ADDITION['exercise_id']} is "
                         f"{names_by_id.get(ADDITION['exercise_id'])!r}")

    routines = load("routines")
    routine_exercises = load("routine_exercises")
    rid = ADDITION["routine_id"]
    rows = [x for x in routine_exercises if x["routine_id"] == rid]
    if ADDITION["exercise_id"] in {x["exercise_id"] for x in rows}:
        print(f"skip movement (exists): {rid} {ADDITION['name']}")
        return
    xrow = {k: None for k in routine_exercises[0]}
    xrow.update(id=max(x["id"] for x in routine_exercises) + 1, routine_id=rid,
                exercise_id=ADDITION["exercise_id"], position=max(x["position"] for x in rows) + 1,
                sets=ADDITION["sets"], reps=ADDITION["reps"], rest=ADDITION["rest"], notes=ADDITION["notes"])
    routine_exercises.append(xrow)
    routine = next(r for r in routines if r["id"] == rid)
    routine["notes"] = ((routine["notes"] or "") + ADDITION["notes_addendum"]).strip()
    routine["source_name"] = (f"{routine['source_name']}; {ADDITION['source']}" if routine["source_name"]
                              else ADDITION["source"])
    routine["duration_minutes"] += ADDITION["minutes"]
    routine["time_commitment"] = f'{routine["duration_minutes"]} min'
    save("routines", routines)
    save("routine_exercises", routine_exercises)
    print(f"movement added: {rid} {ADDITION['exercise_id']} {ADDITION['name']}")


if __name__ == "__main__":
    main()
