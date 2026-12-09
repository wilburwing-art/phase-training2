#!/usr/bin/env python3
"""Add an isometric quad hold for the patellar tendon to the badminton lower-body block.

Backlog 2026-11e 4.39. The badminton set (61, 216, 218, 502 to 504) held no exercise with a prehab or rehab row for
patellar-tendinopathy (1), while 4.37 gave badminton a `common` patellar tendinopathy row.

- Spanish Squat (Isometric Hold) (1202, tagged rehab_early for 1), 4 x 45 s, appended to 502 "Badminton:
  Lower-Body Resistance Block" after the calf drop 4.38 added. 502 is the badminton routine that already loads the
  quadriceps in the gym, and badminton and badminton-doubles carry it. Source for the movement: Rio E, van Ark M,
  Docking S, Moseley GL, Kidgell D, Gaida JE, van den Akker-Scheek I, Zwerver J, Cook J (Monash University; La Trobe
  University; University Medical Center Groningen; University of South Australia; University of Canberra), Clin J
  Sport Med 2017;27(3):253-259, doi 10.1097/JSM.0000000000000364: an in-season trial in 20 subelite volleyball and
  basketball players with patellar tendinopathy, isometric leg extension holds at 60 degrees knee flexion and 80%
  of maximal voluntary contraction, 4 times a week for 4 weeks, gave more immediate pain relief than isotonic work.
  The catalog has no isometric leg extension row; the Spanish squat hold at the same knee angle stands in, as it
  does in tennis routine 577. The abstract prints no set count or hold time; 4 x 45 s is the 577 dose.
  Badminton risk: Couppé C, Kongsgaard M, Aagaard P, Vinther A, Boesen M, Kjaer M, Magnusson SP (Institute of
  Sports Medicine Copenhagen, Bispebjerg Hospital; University of Copenhagen), Scand J Med Sci Sports
  2013;23(2):e89-95, doi 10.1111/sms.12023: in elite male badminton players, patellar tendinopathy sat on the lead
  (forward lunge) leg, and players with it had a smaller distal patellar tendon cross-section on both legs.

One search pass (2 searches, 3 reads) found no trial of patellar tendon loading for prevention in badminton.

The written Xie et al. arm stays as printed; the added row and the notes say it is ours.

Idempotent: an existing movement is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

RIO = ("Rio E, van Ark M, Docking S, Moseley GL, Kidgell D, Gaida JE, van den Akker-Scheek I, Zwerver J, Cook J "
       "(Monash University; La Trobe University; University Medical Center Groningen; University of South Australia; "
       "University of Canberra). Isometric Contractions Are More Analgesic Than Isotonic Contractions for Patellar "
       "Tendon Pain: An In-Season Randomized Clinical Trial. Clin J Sport Med 2017;27(3):253-259, "
       "doi 10.1097/JSM.0000000000000364")
COUPPE = ("Couppé C, Kongsgaard M, Aagaard P, Vinther A, Boesen M, Kjaer M, Magnusson SP (Institute of Sports "
          "Medicine Copenhagen, Bispebjerg Hospital; University of Copenhagen). Differences in tendon properties in "
          "elite badminton players with or without patellar tendinopathy. Scand J Med Sci Sports 2013;23(2):e89-95, "
          "doi 10.1111/sms.12023")

ADDITION = {
    "routine_id": 502, "exercise_id": 1202, "name": "Spanish Squat (Isometric Hold)",
    "sets": 4, "reps": "45 s", "rest": "60 sec",
    "notes": ("Added for the patellar tendon after the study arm. Strap behind the knees, sit back to about 60 "
              "degrees of knee bend and hold. Hard but not painful. Sets and hold time are ours."),
    "minutes": 6,
    "notes_addendum": (" Added after the study arm: an isometric quad hold for the patellar tendon. In elite "
                       "badminton players patellar tendinopathy sat on the forward-lunge leg (Couppé et al., Scand "
                       "J Med Sci Sports 2013), and in-season volleyball and basketball players with patellar "
                       "tendon pain got more relief from isometric quad holds at 60 degrees than from isotonic work "
                       "(Rio et al., Clin J Sport Med 2017). The Spanish squat hold stands in for their leg "
                       "extension hold. The dose is ours."),
    "source": f"{RIO} (isometric quad hold); {COUPPE}",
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
