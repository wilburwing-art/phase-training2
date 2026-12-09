#!/usr/bin/env python3
"""Give pickleball an Achilles injury row and eccentric calf work in the over-50 routine.

Backlog 2026-11e 4.26. Kingston et al., Foot Ankle Int 2024, name Achilles tendon rupture the most common diagnosis
(39.4%) in 198 pickleball foot and ankle patients, mean age 58.3. Pickleball had no Achilles row. The catalog holds
achilles-tendinopathy (41) and no rupture injury; the row goes on 41 and its note names the rupture finding.
Rupture and tendinopathy share the prevention lever the source names (calf strength), and 41 already carries the
prehab and contraindication tags the serving filter reads.

- Calf Drop Eccentric (704, tagged prehab for 41), 2 x 12 per leg, into 217 "Over-50 Pickleballer Joint Health",
  which pickleball, pickleball-doubles and pickleball-singles carry. Source: Michael Fredericson, MD (head
  physician, Stanford track and field; Team USA physician, Tokyo 2021), as reported by Conley, Stanford Medicine News
  Center, 2024-08-20: before play, calf raises on a step (straight leg, bent knee and eccentric), which he calls
  more protective than stretching. No sets or reps are printed; ours are.

No trial tests calf loading to prevent rupture in older racquet players: one search pass found reviews and the
Stanford piece only (a 2022 narrative review in Int J Racket Sports Sci calls racket-sport ATR research limited).

704 also carries a `contraindicated` row for 41, so a user who reports Achilles tendinopathy has it dropped; that
dual tagging is 4.28.

Idempotent: an existing prevalence row or movement is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

PICKLEBALL = 346
ACHILLES = 41
KINGSTON = ("Kingston K, Parker EB, Higgins A, Smith JT. Emerging Patterns of Foot and Ankle Injuries in "
            "Pickleball Players: A Short Report. Foot Ankle Int 2024;45:1266-1269, doi 10.1177/10711007241271215")
FREDERICSON = ("Michael Fredericson, MD (head physician, Stanford track and field), as reported by Conley M. Fear, "
               "loathing and pickleball? How to avoid serious injuries. Stanford Medicine News Center, 2024-08-20")
FREDERICSON_URL = "https://med.stanford.edu/news/insights/2024/08/pickleball-injuries-achilles-calf-how-to-avoid.html"

PREVALENCE = {
    "injury_id": ACHILLES, "sport_id": PICKLEBALL, "prevalence": "common",
    "notes": ("Achilles tendon rupture was the most common diagnosis (39.4%) in 198 pickleball foot and ankle "
              "patients, mean age 58.3; the catalog has no rupture injury, so the row sits on Achilles "
              f"tendinopathy. {KINGSTON}."),
}

ADDITION = {
    "routine_id": 217, "exercise_id": 704, "name": "Calf Drop Eccentric",
    "sets": 2, "reps": "12 per leg", "rest": "45 sec",
    "notes": ("Stand on the edge of a step, rise on both feet, lower slowly on one. A hand on a rail. Sets and reps "
              "are ours."),
    "minutes": 4,
    "notes_addendum": (" Eccentric calf work is added for the Achilles: rupture is the most common pickleball foot "
                       "and ankle diagnosis (Kingston et al., Foot Ankle Int 2024), and a Stanford sports medicine "
                       "physician advises calf raises on a step, eccentric among them, before play (Fredericson, "
                       "Stanford Medicine 2024)."),
    "source": f"{FREDERICSON} (eccentric calf); {KINGSTON}",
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

    prevalence = load("injury_sport_prevalence")
    if any(r["injury_id"] == ACHILLES and r["sport_id"] == PICKLEBALL for r in prevalence):
        print("skip prevalence (exists)")
    else:
        prevalence.append(PREVALENCE)
        save("injury_sport_prevalence", prevalence)
        print("prevalence added: pickleball achilles-tendinopathy common")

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
