#!/usr/bin/env python3
"""Cover golfer's elbow, finger pulley and landing ankle sprain in the climbing set.

Backlog 2026-11e 4.36. `audit_inherited_injury_fit.py` listed three injuries for bouldering-indoor (own + parent
bouldering) that no exercise in the bouldering set (routines 1, 2, 3, 6, 7, 10, 12, 306 to 309) covered with a prehab
or rehab role: golfers-elbow (51), finger-pulley (54) and ankle-sprain-lateral (40). The same set is carried by
climbing, bouldering, bouldering-indoor and sport-climbing.

Golfer's elbow. Routine 12 "Climber Elbow Prehab (Medial + Lateral)" already cites Hörst's climber's elbow protocol.
That protocol (Hörst E, "Treating 'Climber's Elbow': Rehab and Prehab Protocol", trainingforclimbing.com, updated
2025-04-18, first posted 2015-02) treats medial epicondyle pain ("golfer's elbow" or "climber's elbow") with flexor
stretches, eccentric sledgehammer pronation (2 x 15 to 20 per hand) and "two or three 15- to 20-second mid-range-of-
motion lock-offs" on a neutral grip, and says to keep the exercises up indefinitely as preventive measures. Lock-Off
Hold (90°) (4) is already in routine 12 at 3 sets with no dose; this tags it prehab for golfers-elbow and sets its
row to the source's dose. It names no palms-up wrist curl, so Seated Palms Up Wrist Curl (1073) stays out. The
sledgehammer pronation has no catalog row.

Finger pulley. Bennett J (physiotherapist, Sheffield Climbing Clinic), "Pulley Problems: Understanding, Navigating
and Rehabbing the Injuries", 2026-03-10: daily isometric hangs on a fingerboard or a pick-up edge, strict half crimp
on a 20 mm or larger edge, about 50% of the load that first brought on symptoms, 20 to 30 s, 4 to 6 sets, 60 to 90 s
rest, progressing by small weights or smaller edges. It also says building strength and tolerance in several grip
positions reduces injury risk. The pick-up edge version is Active-Recruitment Finger Pull (No-Hang) (1196), tagged
here rehab_late for finger-pulley. Serving it to uninjured climbers at a moderate effort, 3 times a week, is ours.

Landing ankle sprain. Beurienne E et al., "The art of falling: identifying the falls scenarios associated with
bouldering injuries", Front Sports Act Living 2025;7:1609133 (Laboratoire de Biomécanique Appliquée, Aix Marseille
Université): 245 injured indoor boulderers, ankle sprains the most common injury (28%), 85% of falls involuntary,
74% ending feet first; it proposes falling techniques taught by trainers. Depth Landing (No Rebound) (494) already
holds a prehab row for ankle-sprain-lateral. The paper names no drill or dose; the landing drill and its dose are ours.

Both go into a new prehab routine 579, linked to the four climbing sports routine 12 is linked to. Goal prehab means
`readAuthoredRoutineIds` does not serve it as a plan day; it shows in the Library.
Idempotent: an existing routine, row, tag or link is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

GOLFERS_ELBOW, FINGER_PULLEY = 51, 54
LOCK_OFF, FINGER_PULL, DEPTH_LANDING = 4, 1196, 494
ELBOW_ROUTINE, ROUTINE = 12, 579
SPORTS = {100: "climbing", 101: "bouldering", 102: "bouldering-indoor", 104: "sport-climbing"}

HORST = ("Hörst E (climbing coach and author). Treating 'Climber's Elbow': Rehab and Prehab Protocol. "
         "trainingforclimbing.com, updated 2025-04-18 (first posted 2015-02). "
         "Source: https://trainingforclimbing.com/treating-climbers-elbow-medial-epicondylitis/")
BENNETT = ("Bennett J (physiotherapist, Sheffield Climbing Clinic). Pulley Problems: Understanding, Navigating and "
           "Rehabbing the Injuries. 2026-03-10. Source: https://www.sheffieldclimbingclinic.com/post/"
           "pulley-problems-understanding-navigating-and-rehabbing-the-injuries")
BEURIENNE = ("Beurienne E, Bailly N, Luiggi M, Martha C, Bruna-Rosso C, Wylomanski M, Behr M, Dorsemaine M. The art of "
             "falling: identifying the falls scenarios associated with bouldering injuries. Front Sports Act Living "
             "2025;7:1609133. doi:10.3389/fspor.2025.1609133")

TAGS = [
    (LOCK_OFF, "Lock-Off Hold (90°)", GOLFERS_ELBOW, "prehab",
     f"Golfer's elbow (medial, 'climber's elbow') prehab: two or three 15 to 20 s mid-range lock-offs on a neutral "
     f"grip, kept up indefinitely as a preventive measure. {HORST}"),
    (FINGER_PULL, "Active-Recruitment Finger Pull (No-Hang)", FINGER_PULLEY, "rehab_late",
     f"Pulley strain rehab: isometric half-crimp loading on a 20 mm or larger edge, fingerboard or pick-up edge, "
     f"about 50% of the load that first brought on symptoms, 20 to 30 s, 4 to 6 sets, daily, progressing by small "
     f"weights or smaller edges; building tolerance in several grip positions reduces injury risk. {BENNETT}"),
]

ROUTINE_ROW = {
    "id": ROUTINE,
    "name": "Boulderer Finger and Landing Prehab",
    "slug": "boulderer-finger-landing-prehab",
    "description": "Sub-maximal half-crimp pulls on a big edge for the finger pulleys, then stuck depth landings "
                   "for the ankle sprains that feet-first falls cause.",
    "goal": "prehab",
    "difficulty": "beginner",
    "phase": "maintenance",
    "duration_minutes": 15,
    "frequency": "3x/week",
    "environment": "home",
    "time_commitment": "15 min",
    "ideal_schedule": "before a session as part of the warm-up, or on a rest day",
    "notes": "Finger pulls follow a physiotherapist's pulley rehab protocol (Bennett, Sheffield Climbing Clinic "
             "2026): strict half crimp on a 20 mm or larger edge, 20 to 30 s holds, 4 to 6 sets; serving it to "
             "uninjured climbers at a moderate effort 3 times a week is ours. Landings answer Beurienne et al. 2025 "
             "(ankle sprains the most common bouldering injury, 74% of falls end feet first); the paper names no "
             "drill, so the landing drill and its dose are ours.",
    "source_name": f"{BENNETT}; {BEURIENNE}",
    "source_url": "https://www.sheffieldclimbingclinic.com/post/"
                  "pulley-problems-understanding-navigating-and-rehabbing-the-injuries",
    "tags": json.dumps(["prehab", "climbing", "bouldering", "fingers", "pulley", "ankle", "landing"]),
    "created_at": "2026-12-09 12:00:00",
    "updated_at": "2026-12-09 12:00:00",
}

# (exercise_id, catalog name, sets, reps, rest, row note)
MOVEMENTS = [
    (FINGER_PULL, "Active-Recruitment Finger Pull (No-Hang)", 4, "20-30 sec per hand", "60-90 sec",
     "Strict half crimp, four fingers, on a 20 mm or larger edge. Pull at a moderate effort you could hold for "
     "30 s, well below a max pull. Progress over weeks with a little more pull or a slightly smaller edge."),
    (DEPTH_LANDING, "Depth Landing (No Rebound)", 3, "4-6", "60 sec",
     "Step off a 12 to 18 inch box onto a crash pad or mat and stick the landing on both feet, knees soft and "
     "over the toes. Most bouldering falls end feet first."),
]


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    names_by_id = {e["id"]: e["name"] for e in load("exercises")}
    for eid, name, *_ in TAGS + MOVEMENTS:
        if names_by_id.get(eid) != name:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: id {eid} is {names_by_id.get(eid)!r}")
    injuries = {i["id"]: i["slug"] for i in load("common_injuries")}
    for iid, slug in ((GOLFERS_ELBOW, "golfers-elbow"), (FINGER_PULLEY, "finger-pulley"), (40, "ankle-sprain-lateral")):
        if injuries.get(iid) != slug:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: injury {iid} is not {slug}")
    sports = {s["id"]: s["slug"] for s in load("sport_categories")}
    for sid, slug in SPORTS.items():
        if sports.get(sid) != slug:
            raise SystemExit(f"CATALOG MISMATCH, nothing written: sport {sid} is not {slug}")

    eir = load("exercise_injury_relevance")
    have = {(r["exercise_id"], r["injury_id"], r["role"]) for r in eir}
    tagged = 0
    for eid, name, iid, role, note in TAGS:
        if (eid, iid, "contraindicated") in have:
            raise SystemExit(f"CONTRAINDICATED, nothing written: {eid} {name} for injury {iid}")
        if (eid, iid, role) in have:
            print(f"skip tag (exists): {eid} {name} {role}")
            continue
        eir.append({"exercise_id": eid, "injury_id": iid, "role": role, "notes": note})
        tagged += 1
        print(f"tagged: {eid} {name} {role} for {injuries[iid]}")

    routine_exercises = load("routine_exercises")
    lock_off_row = next(x for x in routine_exercises if x["routine_id"] == ELBOW_ROUTINE and x["exercise_id"] == LOCK_OFF)
    new_dose = dict(sets=3, reps="15-20 sec", rest="60 sec",
                    notes="Neutral grip, elbows at about 90 degrees, mid-range. Two or three holds of 15 to 20 "
                          "seconds for the medial elbow (Hörst 2025).")
    dose_changed = any(lock_off_row.get(k) != v for k, v in new_dose.items())
    lock_off_row.update(new_dose)

    routines = load("routines")
    existing = next((r for r in routines if r["id"] == ROUTINE), None)
    if existing and existing["slug"] != ROUTINE_ROW["slug"]:
        raise SystemExit(f"routine id {ROUTINE} is taken by {existing['slug']!r}, nothing written")
    added_routine = existing is None
    if added_routine:
        routines.append({k: ROUTINE_ROW.get(k) for k in routines[0]})
        print(f"routine added: {ROUTINE} {ROUTINE_ROW['name']}")

    present = {x["exercise_id"] for x in routine_exercises if x["routine_id"] == ROUTINE}
    next_id = max(x["id"] for x in routine_exercises) + 1
    added_rows = 0
    for position, (eid, _name, sets, reps, rest, row_note) in enumerate(MOVEMENTS, start=1):
        if eid in present:
            continue
        xrow = {k: None for k in routine_exercises[0]}
        xrow.update(id=next_id, routine_id=ROUTINE, exercise_id=eid, position=position, sets=sets, reps=reps,
                    rest=rest, notes=row_note)
        routine_exercises.append(xrow)
        next_id += 1
        added_rows += 1

    links = load("routine_sports")
    linked = {r["sport_id"] for r in links if r["routine_id"] == ROUTINE}
    new_links = [sid for sid in SPORTS if sid not in linked]
    for sid in new_links:
        links.append({"routine_id": ROUTINE, "sport_id": sid})
        print(f"linked: {ROUTINE} to {SPORTS[sid]}")

    if added_routine:
        save("routines", routines)
    if added_rows or dose_changed:
        save("routine_exercises", routine_exercises)
    if new_links:
        save("routine_sports", links)
    if tagged:
        save("exercise_injury_relevance", eir)


if __name__ == "__main__":
    main()
