#!/usr/bin/env python3
"""Add eccentric calf work for the Achilles to the badminton lower-body block.

Backlog 2026-11e 4.38. The badminton set (61, 216, 218, 502 to 504) held Standing Calf Raise (112), tagged only
`contraindicated` for achilles-tendinopathy (41), and no exercise with a prehab or rehab row for 41, while 4.37 gave
badminton a `common` Achilles row.

- Calf Drop Eccentric (704, tagged prehab for 41), 2 x 12 per leg, appended to 502 "Badminton: Lower-Body
  Resistance Block" after its calf raise. 502 is the badminton routine already loading the calf in the gym, and
  badminton and badminton-doubles carry it. Source for the movement: Jayanthi N (MD, USPTA; Loyola University
  Chicago Stritch School of Medicine), "Tendinopathy in tennis", Aspetar Sports Med J 2014;3, who names heel-drop
  eccentric loading for the Achilles in a lunge-and-jump racquet sport (the same source 4.15 used for tennis).
  He prints no dose; ours is the 4.26 dose. Badminton risk: Kaldau NC (MD), Nedergaard NJ (PhD), Hölmich P (DMSc),
  Bencke J (PhD) (Sports Orthopedic Research Center Copenhagen, Amager-Hvidovre Hospital), J Sports Sci Med
  2022;21:224-232, doi 10.52082/jssm.2022.224: 21% (639/3059) of Achilles ruptures in a Danish registry occurred
  in badminton, most on single-leg rear-court landings.

One search pass found no trial of calf loading for Achilles prevention in badminton: Kaldau et al. recommend landing
technique only, and the Stepper et al. 2025 systematic review names strength training without a muscle or dose.

The written Xie et al. arm stays as printed; the added row and the notes say it is ours.

Idempotent: an existing movement is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

JAYANTHI = ("Jayanthi N (MD, USPTA; Loyola University Chicago Stritch School of Medicine). Tendinopathy in tennis. "
            "Aspetar Sports Med J 2014;3")
KALDAU = ("Kaldau NC, Nedergaard NJ, Hölmich P, Bencke J (Sports Orthopedic Research Center Copenhagen; Human "
          "Movement Analysis Laboratory, Amager-Hvidovre Hospital). Adjusted Landing Technique Reduces the Load on "
          "the Achilles Tendon in Badminton Players. J Sports Sci Med 2022;21:224-232, doi 10.52082/jssm.2022.224")

ADDITION = {
    "routine_id": 502, "exercise_id": 704, "name": "Calf Drop Eccentric",
    "sets": 2, "reps": "12 per leg", "rest": "45 sec",
    "notes": ("Added for the Achilles after the study arm. Stand on the edge of a step, rise on both feet, "
              "lower slowly on one. A hand on a rail. Sets and reps are ours."),
    "minutes": 4,
    "notes_addendum": (" Added after the study arm: eccentric calf drops for the Achilles. Badminton accounted for 21% "
                       "of Achilles ruptures in a Danish registry, most on single-leg rear-court landings (Kaldau "
                       "et al., J Sports Sci Med 2022), and a tennis tendinopathy review names heel-drop eccentric "
                       "loading for the Achilles (Jayanthi, Aspetar 2014). The dose is ours."),
    "source": f"{JAYANTHI} (eccentric calf); {KALDAU}",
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
