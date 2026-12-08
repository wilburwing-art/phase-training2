#!/usr/bin/env python3
"""Add a sourced lower-leg routine to the tennis set and the three lower-limb injury rows tennis lacked.

Backlog 2026-11e 4.15. The tennis routines (60, 61, 64, 65, 214, 216, 218) held no calf, Achilles or
patellar tendon work, and `injury_sport_prevalence` listed no ankle sprain, Achilles tendinopathy or
patellar tendinopathy for tennis (341). Sources meet the Phase 4 standard: named authors with credentials
or affiliations, named venues. Movements and doses are distilled. The notes are ours.

The routine is tagged to tennis and the three children that inherit the tennis set (singles, doubles,
hard). tennis-clay is left to 6.6. Idempotent: an existing slug or injury row is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"
CREATED = "2026-12-07 00:00:00"

TENNIS_SET = (341, 342, 343, 345)  # tennis, tennis-singles, tennis-doubles, tennis-hard

SINKOVIC = ("Sinkovic F, Novak D (Faculty of Kinesiology, University of Zagreb), Foretic N (Faculty of "
            "Kinesiology, University of Split), Kim J (Korea University), Subramanian SV (Harvard T.H. Chan "
            "School of Public Health). The plyometric treatment effects on change of direction speed and "
            "reactive agility in young tennis players: a randomized controlled trial. Front Physiol "
            "2023;14:1226831, Table 2 (distilled); with Jayanthi N (MD, USPTA; Loyola University Chicago "
            "Stritch School of Medicine). Tendinopathy in tennis. Aspetar Sports Med J 2014;3 (tendon loading)")
SINKOVIC_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC10443219/"

PLYO = "fast, full intent, quiet landings"
TENDON = "slow and heavy enough to feel the tendon work"

ROUTINE = dict(
    name="Tennis: Lower-Leg Spring and Tendon",
    phase="base", goal="power", minutes=35, sports=TENNIS_SET,
    credit=SINKOVIC, url=SINKOVIC_URL,
    notes="Source for the jumps: week 3 of a 6 week plyometric program in young tennis players, two 30 to 45 "
          "minute sessions a week done alongside normal tennis training; rest 30 to 60 s between sets and 90 "
          "to 120 s between exercises. The paper names no season. The tendon block is added from Jayanthi, "
          "who names heel-drop eccentric loading for the Achilles and decline squat loading for the patellar "
          "tendon and reports that patellar eccentric work done in season did not help, so the routine sits "
          "in base (off-season). Jayanthi prints no doses; the tendon doses here are our working rule. "
          "Source movements with no catalog row: ankle cone hops (pogo hops stand in), 1-leg lateral ankle "
          "hops and lateral hurdle hops (left out; the lateral bound covers side-to-side), decline squat (the "
          "Spanish squat hold stands in).",
    movements=[
        (613, "Pogo Hops (Ankle Stiffness)", 3, "10", PLYO,
         "Source: 1-leg lateral ankle hops 3 x 10. Pogo hops on two feet stand in; progress to one leg."),
        (230, "Squat Jump (Counter-Movement)", 3, "10", PLYO, "Source: counter-movement jump 3 x 10."),
        (52, "Broad Jump", 3, "4", PLYO, "Source: 1:2 broad jumps 3 x 4 (take off on one, land on two)."),
        (329, "Lateral Bound to Stick", 3, "8", PLYO, "Source: zig-zag bounds with a stick 3 x 8."),
        (704, "Calf Drop Eccentric", 3, "15 per side", TENDON,
         "Achilles loading from Jayanthi. Rise on two feet, lower on one over 3 s. Dose is ours."),
        (1202, "Spanish Squat (Isometric Hold)", 4, "45 s", TENDON,
         "Patellar tendon loading from Jayanthi, standing in for the decline squat. Dose is ours. Skip "
         "in-season."),
    ],
)

PLUIM = ("Pluim BM, Staal JB, Windler GE, Jayanthi N. Tennis injuries: occurrence, aetiology, and prevention. "
         "Br J Sports Med 2006;40:415-423")
JAYANTHI = "Jayanthi N. Tendinopathy in tennis. Aspetar Sports Med J 2014;3"

INJURIES = [
    # (injury_id, slug, prevalence, notes)
    (40, "ankle-sprain-lateral", "common",
     f"Sprain is the most frequent injury type in several tennis cohorts, ankle first among them. {PLUIM}, Table 2."),
    (41, "achilles-tendinopathy", "occasional",
     f"Achilles complaints were 15% of complaints in a 17.5 year follow-up of recreational players. {PLUIM}, "
     f"Table 2; {JAYANTHI}."),
    (1, "patellar-tendinopathy", "occasional",
     f"Named among the common tendinopathies in tennis; no tennis incidence figure is published. {JAYANTHI}."),
]


def slugify(name):
    out = []
    for ch in name.lower():
        if ch.isalnum():
            out.append(ch)
        elif ch in " -/&+'.:,":
            out.append("-")
    s = "".join(out)
    while "--" in s:
        s = s.replace("--", "-")
    return s.strip("-")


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
    routine_sports = load("routine_sports")
    prevalence = load("injury_sport_prevalence")

    names_by_id = {e["id"]: e["name"] for e in exercises}
    bad = [(i, n, names_by_id.get(i)) for i, n, *_ in ROUTINE["movements"] if names_by_id.get(i) != n]
    slugs_by_id = {i["id"]: i["slug"] for i in injuries}
    bad += [(i, s, slugs_by_id.get(i)) for i, s, *_ in INJURIES if slugs_by_id.get(i) != s]
    if bad:
        print("CATALOG MISMATCH, nothing written:")
        for i, expected, actual in bad:
            print(f"  id {i}: expected {expected!r}, catalog has {actual!r}")
        raise SystemExit(1)

    slug = slugify(ROUTINE["name"])
    if slug in {r["slug"] for r in routines}:
        print(f"skip routine (exists): {slug}")
    else:
        rid = max(r["id"] for r in routines) + 1
        next_re_id = max(r["id"] for r in routine_exercises) + 1
        row = {k: None for k in routines[0]}
        row.update(
            id=rid, name=ROUTINE["name"], slug=slug, goal=ROUTINE["goal"],
            difficulty="intermediate", phase=ROUTINE["phase"],
            duration_minutes=ROUTINE["minutes"], frequency="2x/week",
            environment="gym", time_commitment=f'{ROUTINE["minutes"]} min',
            notes=ROUTINE["notes"], source_name=ROUTINE["credit"], source_url=ROUTINE["url"],
            created_at=CREATED, updated_at=CREATED,
        )
        routines.append(row)
        for sport in ROUTINE["sports"]:
            routine_sports.append({"routine_id": rid, "sport_id": sport})
        for pos, (ex_id, _name, sets, reps, effort, note) in enumerate(ROUTINE["movements"], start=1):
            xrow = {k: None for k in routine_exercises[0]}
            xrow.update(id=next_re_id, routine_id=rid, exercise_id=ex_id, position=pos,
                        sets=sets, reps=reps, notes=f"Effort: {effort}. Note: {note}")
            routine_exercises.append(xrow)
            next_re_id += 1
        print(f"routine added: {rid} {ROUTINE['name']}")

    have = {(p["injury_id"], p["sport_id"]) for p in prevalence}
    for injury_id, _slug, level, notes in INJURIES:
        if (injury_id, 341) in have:
            print(f"skip injury row (exists): {injury_id}")
            continue
        prevalence.append({"injury_id": injury_id, "sport_id": 341, "prevalence": level, "notes": notes})
        print(f"injury row added: {injury_id} {level}")

    save("routines", routines)
    save("routine_exercises", routine_exercises)
    save("routine_sports", routine_sports)
    save("injury_sport_prevalence", prevalence)


if __name__ == "__main__":
    main()
