#!/usr/bin/env python3
"""Give the pickleball set ankle prehab: single-leg balance in the over-50 routine.

Backlog 2026-11e 4.20. Pickleball, pickleball-doubles and pickleball-singles carry the tennis set minus 65 and
577, so lateral ankle sprain, their common injury row, had no prehab or rehab exercise. Routine 577 covers it for
tennis with Lateral Bound to Stick, but its pogo hops, jumps and calf drops suit a younger player. Pickleball
players skew older: in Kingston et al., Foot Ankle Int 2024, patients with pickleball foot and ankle injuries had
a mean age of 58.3, and 15.5% of injuries came from inverting the foot and ankle. So the movement goes into 217
"Over-50 Pickleballer Joint Health", which all three pickleball sports already carry.

- Single-Leg Relevé with Balance (511), 2 x 30 s per leg. Sources:
  - Myers and Hanks, Healthcare (Basel) 2025, a 10 week program for senior pickleball players run by a physical
    therapist, holds a dual-task single-leg balance activity in its home program, 2-3 times a week. The outcome
    was falls and fear of falling, not sprains, and no sets or reps are printed.
  - McGuine and Keene, Am J Sports Med 2006, a randomised trial of balance training in 765 high school soccer
    and basketball players: ankle sprains 1.13 against 1.87 per 1000 exposures (P = .04).
  Sets and hold times are ours.

Left out: Achilles tendon rupture, Kingston's most common diagnosis (39.4%), has no pickleball injury row; that
is a separate backlog item. 511 is contraindicated for Achilles tendinopathy and calf strain, and served authored
routines drop it for a user who reports either.

Idempotent: a movement already in its routine is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

MYERS = ("Myers B, Hanks J (Department of Physical Therapy, University of Tennessee at Chattanooga). Effect of a "
         "Multi-Faceted Training Program on Falls in Senior Pickleball Players. Healthcare (Basel) "
         "2025;13(18):2298")
MYERS_URL = "https://doi.org/10.3390/healthcare13182298"
MCGUINE = ("McGuine TA, Keene JS. The effect of a balance training program on the risk of ankle sprains in high "
           "school athletes. Am J Sports Med 2006;34(7):1103-1111, doi 10.1177/0363546505284191")
KINGSTON = ("Kingston K, Parker EB, Higgins A, Smith JT. Emerging Patterns of Foot and Ankle Injuries in "
            "Pickleball Players: A Short Report. Foot Ankle Int 2024;45:1266-1269, doi 10.1177/10711007241271215")

ADDITIONS = [
    {
        "routine_id": 217,
        "exercise_id": 511,
        "name": "Single-Leg Relevé with Balance",
        "sets": 2, "reps": "30 sec per leg", "rest": "30 sec", "rpe": None,
        "notes": ("C1 single-leg balance. Rise onto the ball of one foot and hold, a hand near a wall. Make it "
                  "harder by tossing and catching a ball while you hold. Sets and hold times are ours."),
        "minutes": 4,
        "notes_addendum": (" Single-leg balance is added for the ankle: a senior pickleball program (Myers and "
                           "Hanks, Healthcare 2025) holds a single-leg balance activity 2-3 times a week, and a "
                           "balance program cut ankle sprains in a randomised trial of high school athletes "
                           "(McGuine and Keene, AJSM 2006: 1.13 against 1.87 per 1000 exposures). Pickleball "
                           "foot and ankle patients average 58 years old (Kingston et al., Foot Ankle Int 2024)."),
        "source_name": f"{MYERS}; {MCGUINE}; {KINGSTON}", "source_url": MYERS_URL, "block": "single-leg balance",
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
