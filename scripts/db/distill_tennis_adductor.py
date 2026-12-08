#!/usr/bin/env python3
"""Add adductor work for the clay slide to tennis routine 577 and the adductor-strain row tennis lacked.

Backlog 2026-11e 4.16. The eight routines tennis-clay carries (60, 61, 64, 65, 214, 216, 218, 577) held no
Copenhagen lift, adductor squeeze or lateral lunge, and `injury_sport_prevalence` had no groin or adductor
row for tennis (341). Sources meet the Phase 4 standard: named authors with credentials or affiliations,
named venues. Neither source prints exercise doses, so the doses are our working rule and the notes say so.

The movements go into 577, which all five tennis sports already carry (tennis, singles, doubles, clay,
hard), so the routine sets do not change. Idempotent: a movement already in 577 or an existing injury row
is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"
ROUTINE_ID = 577
TENNIS = 341

ESSENMACHER = ("Essenmacher J (DPT, PT, MS, ATC; Director, Sports Science and Medicine Education, WTA Tour), "
               "Rosa B (MS, LAT, ATC; WTA Tour). Injury trends in professional tennis across different surfaces. "
               "Aspetar Sports Med J 2024;13 (Targeted Topic: Sports Medicine in Tennis)")
MORENO = ("Moreno-Pérez V (Universidad Miguel Hernández), López-Samanes A (Universidad Francisco de Vitoria) "
          "et al. The acute effect of match-play on hip range of motion and isometric strength in elite tennis "
          "players. PeerJ 2019;7:e7940")

ADDUCTOR = "slow and controlled, squeeze hard"

NOTES_ADDENDUM = (" The adductor block is added from Essenmacher and Rosa (WTA Tour), who name groin and "
                  "adductor injuries as common on clay from overstretching while sliding, stopping and changing "
                  "direction, and from Moreno-Pérez et al., who found adductor strength and the adductor to "
                  "abductor ratio lower after a match. Neither prints exercises or doses; the movements and doses "
                  "are our working rule. Start with the ball squeeze; move to the Copenhagen lift once the "
                  "squeeze is easy and pain free.")
SOURCE_ADDENDUM = f"; {ESSENMACHER} and {MORENO} (adductor block)"

MOVEMENTS = [
    # (exercise_id, catalog name, sets, reps, effort, note)
    (550, "Adductor Ball Squeeze (Supine)", 3, "5 x 5 s", ADDUCTOR,
     "Entry level adductor loading. Dose is ours."),
    (227, "Lateral Lunge", 3, "8 per side", "controlled, sit back into the wide stance",
     "Trains the wide braking stance of a clay slide. Dose is ours."),
    (237, "Copenhagen Adductor Lift (Dynamic)", 2, "6 per side", ADDUCTOR,
     "Progression from the ball squeeze. Short lever (knee on the bench) first. Dose is ours."),
]
ADDED_MINUTES = 10

INJURY = (35, "adductor-strain", "common",
          "Groin and adductor injuries are named as common on clay from overstretching with sliding, sudden "
          f"stopping and change of direction. {ESSENMACHER}. Groin injuries reported at 2.84 per 1,000 match "
          f"hours and 25% of acute injuries in elite junior players, as cited in {MORENO}.")


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    exercises = load("exercises")
    injuries = load("common_injuries")
    routines = load("routines")
    routine_exercises = load("routine_exercises")
    prevalence = load("injury_sport_prevalence")

    names_by_id = {e["id"]: e["name"] for e in exercises}
    bad = [(i, n, names_by_id.get(i)) for i, n, *_ in MOVEMENTS if names_by_id.get(i) != n]
    slugs_by_id = {i["id"]: i["slug"] for i in injuries}
    if slugs_by_id.get(INJURY[0]) != INJURY[1]:
        bad.append((INJURY[0], INJURY[1], slugs_by_id.get(INJURY[0])))
    if bad:
        print("CATALOG MISMATCH, nothing written:")
        for i, expected, actual in bad:
            print(f"  id {i}: expected {expected!r}, catalog has {actual!r}")
        raise SystemExit(1)

    routine = next(r for r in routines if r["id"] == ROUTINE_ID)
    rows = [x for x in routine_exercises if x["routine_id"] == ROUTINE_ID]
    have = {x["exercise_id"] for x in rows}
    pos = max(x["position"] for x in rows) + 1
    next_id = max(x["id"] for x in routine_exercises) + 1
    added = 0
    for ex_id, name, sets, reps, effort, note in MOVEMENTS:
        if ex_id in have:
            print(f"skip movement (exists): {ex_id} {name}")
            continue
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=ROUTINE_ID, exercise_id=ex_id, position=pos,
                    sets=sets, reps=reps, notes=f"Effort: {effort}. Note: {note}")
        routine_exercises.append(xrow)
        print(f"movement added: {ex_id} {name}")
        next_id += 1
        pos += 1
        added += 1

    if added and NOTES_ADDENDUM not in routine["notes"]:
        routine["notes"] += NOTES_ADDENDUM
        routine["source_name"] += SOURCE_ADDENDUM
        routine["duration_minutes"] += ADDED_MINUTES
        routine["time_commitment"] = f'{routine["duration_minutes"]} min'

    if (INJURY[0], TENNIS) in {(p["injury_id"], p["sport_id"]) for p in prevalence}:
        print(f"skip injury row (exists): {INJURY[1]}")
    else:
        prevalence.append({"injury_id": INJURY[0], "sport_id": TENNIS, "prevalence": INJURY[2],
                           "notes": INJURY[3]})
        print(f"injury row added: {INJURY[1]} {INJURY[2]}")

    save("routines", routines)
    save("routine_exercises", routine_exercises)
    save("injury_sport_prevalence", prevalence)


if __name__ == "__main__":
    main()
