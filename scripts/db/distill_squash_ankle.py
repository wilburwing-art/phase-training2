#!/usr/bin/env python3
"""Add single-leg forefoot balance for the ankle to the squash conditioning circuit.

Backlog 2026-11e 4.46. The racquetball set (213, 216, 218, inherited from squash and racquet-sports in 6.26) held
no exercise with a prehab or rehab row for ankle-sprain-lateral (40), while 4.45 gave squash and racquetball a
`common` lateral ankle sprain row.

- Single-Leg Relevé with Balance (511, tagged rehab_late for 40), 3 x 30 s per leg, appended to 213 "Squash
  Conditioning Circuit" after the cross-over step. 213 is the squash routine racquetball inherits, and its last
  three stations are court footwork, so the balance hold lands on legs already tired from lateral work. Source for
  the movement: McGuine TA, Keene JS (University of Wisconsin), Am J Sports Med 2006;34(7):1103-1111, doi
  10.1177/0363546505284191: in 765 high school soccer and basketball players randomized by team, a progressive
  single-leg balance program cut the ankle sprain rate from 1.87 to 1.13 per 1000 exposures; the drop was largest
  in athletes with an earlier sprain. The catalog has no plain single-leg stance or balance board row; the
  single-leg relevé hold stands in, as in badminton routine 502 (4.40). Sets and hold time are ours.
  Squash risk: McCartney, Fallon and Heron (Queen's University Belfast; University of Edinburgh), Sports
  2026;14(2):79, doi 10.3390/sports14020079: ankle 20.81% of injuries in elite English professionals, 30.2% in
  Nigerian and 26.7% in Malaysian players. Racquetball carries the squash data across (4.45).

Lateral Bound to Stick (329) and Depth Landing (No Rebound) (494) carry prehab rows for 40, but both are landing
drills and both carry the same calf-strain-gastroc and achilles contraindications as 511, so the choice rests on
the trial evidence. 511 is contraindicated for calf-strain-gastroc, which squash carries at occasional (4.45).

No new search pass: the movement source is the 4.40 source and the sport source is the 4.45 source.

The written Leedale-Brown circuit stays as printed; the added row and the notes say it is ours.

Idempotent: an existing movement is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

MCGUINE = ("McGuine TA, Keene JS (University of Wisconsin). The Effect of a Balance Training Program on the Risk of "
           "Ankle Sprains in High School Athletes. Am J Sports Med 2006;34(7):1103-1111, "
           "doi 10.1177/0363546505284191")
MCCARTNEY = ("McCartney, Fallon, Heron (Queen's University Belfast; University of Edinburgh). Sports 2026;14(2):79, "
             "doi 10.3390/sports14020079")

ADDITION = {
    "routine_id": 213, "exercise_id": 511, "name": "Single-Leg Relevé with Balance",
    "sets": 3, "reps": "30 s per leg", "rest": "30 sec",
    "notes": ("Added for the ankle after the written circuit. Rise onto the ball of one foot and hold, ankle "
              "straight over the big toe. Eyes open first, then closed. A hand near a wall. Sets and hold time "
              "are ours."),
    "minutes": 5,
    "notes_addendum": (" Added after the written circuit: single-leg forefoot balance for the ankle. The ankle is "
                       "the most injured site in squash, 21% to 30% of injuries (McCartney et al., Sports 2026), "
                       "and a single-leg balance program cut the ankle sprain rate in high school soccer and "
                       "basketball players from 1.87 to 1.13 per 1000 exposures (McGuine and Keene, Am J Sports "
                       "Med 2006). The relevé hold stands in for their floor and board drills. The dose is ours."),
    "source": f"{MCGUINE} (single-leg balance); {MCCARTNEY}",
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
