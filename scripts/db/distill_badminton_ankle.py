#!/usr/bin/env python3
"""Add single-leg forefoot balance for the ankle to the badminton lower-body block.

Backlog 2026-11e 4.40. The badminton set (61, 216, 218, 502 to 504) held no exercise with a prehab or rehab row for
ankle-sprain-lateral (40), while 4.37 gave badminton a `common` lateral ankle sprain row.

- Single-Leg Relevé with Balance (511, tagged rehab_late for 40), 3 x 30 s per leg, appended to 502 "Badminton:
  Lower-Body Resistance Block" after the isometric quad hold 4.39 added. 502 already holds the calf and tendon
  work 4.38 and 4.39 added, and badminton and badminton-doubles carry it. Source for the movement: McGuine TA,
  Keene JS (University of Wisconsin), Am J Sports Med 2006;34(7):1103-1111, doi 10.1177/0363546505284191: in 765
  high school soccer and basketball players randomized by team, a progressive single-leg balance program (four
  weekly phases before the season, then 10 minutes three times a week in season) cut the ankle sprain rate from
  1.87 to 1.13 per 1000 exposures; the drop was largest in athletes with an earlier sprain. The catalog has no
  plain single-leg stance or balance board row; the single-leg relevé hold stands in because badminton sprains
  happen on the forefoot (next source). Sets and hold time are ours.
  Badminton risk and mechanism: Fong DTP, Mok KM, Thompson IM, Wang Y, Shan W, King MA (Loughborough University;
  Lingnan University, Hong Kong), J Sport Health Sci 2023;12(1):139-144, doi
  10.1016/j.jshs.2021.03.007: a televised sprain in an international player stepping laterally and backward to
  the baseline, landing on the forefoot with the ankle 33 degrees plantarflexed and 18 degrees internally rotated.
  The authors put prevention on control of the ankle during forefoot landings.

One search pass (5 searches, 0 full-text reads) found no randomized trial of ankle sprain prevention in badminton:
Malwanage et al. (PLoS One) measured balance and footwork in 20 adolescents, not sprains, and a University of
Malaya neuromuscular warm-up trial for recreational players shows no published results.

The written Xie et al. arm stays as printed; the added row and the notes say it is ours.

Idempotent: an existing movement is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

MCGUINE = ("McGuine TA, Keene JS (University of Wisconsin). The Effect of a Balance Training Program on the Risk of "
           "Ankle Sprains in High School Athletes. Am J Sports Med 2006;34(7):1103-1111, "
           "doi 10.1177/0363546505284191")
FONG = ("Fong DTP, Mok KM, Thompson IM, Wang Y, Shan W, King MA (Loughborough University; Lingnan University, "
        "Hong Kong). A lateral ankle sprain during a lateral backward step in badminton: a case report "
        "of a televised injury incident. J Sport Health Sci 2023;12(1):139-144, doi 10.1016/j.jshs.2021.03.007")

ADDITION = {
    "routine_id": 502, "exercise_id": 511, "name": "Single-Leg Relevé with Balance",
    "sets": 3, "reps": "30 s per leg", "rest": "30 sec",
    "notes": ("Added for the ankle after the study arm. Rise onto the ball of one foot and hold, ankle straight "
              "over the big toe. Eyes open first, then closed. A hand near a wall. Sets and hold time are ours."),
    "minutes": 5,
    "notes_addendum": (" Added after the study arm: single-leg forefoot balance for the ankle. Badminton ankle "
                       "sprains happen landing on the forefoot during a lateral backward step (Fong et al., J Sport "
                       "Health Sci 2023), and a single-leg balance program halved the ankle sprain rate in high "
                       "school soccer and basketball players (McGuine and Keene, Am J Sports Med 2006). The relevé "
                       "hold stands in for their floor and board drills. The dose is ours."),
    "source": f"{MCGUINE} (single-leg balance); {FONG}",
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
