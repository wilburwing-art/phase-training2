#!/usr/bin/env python3
"""Re-source movements for the servable authored routines the 2026-05 prunes left at half their rows or less.

Backlog 2026-11e 4.29. After 4.25 put back the rows it could, 17 routines with a goal the authored path
serves still held half or less of their rows at 528e96b. Each lost movement had no catalog row, so a
row comes back here only as a catalog exercise a source names for that sport (one search pass per
routine, at the Phase 4 source standard). Sets and reps are the source's where it prints them and ours
where it does not; each row's note says which.

- 12 routines get rows from a source and end above half their 528e96b count.
- 107 "Ruck + Mobility Combo" and 279 "Kettlebell Sport Grip & Shoulder Endurance" are retired from their
  sports: 107 is described as mobility bookends and the catalog holds no stretch or mobility rows; 279 is
  grip endurance and no source at the standard named a catalog grip movement for kettlebell sport. Each
  held one row, so neither was served before.
- 2, 230 and 256 stay thin; the backlog item records why.

Idempotent: a movement the routine already lists is skipped, and retiring removes only existing links.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

HORST = ("Hörst E (climbing coach and author). Training the Wrist Stabilizers. trainingforclimbing.com, "
         "2022-12-16 (first published 2016-04)")
PRITCHARD = ("Pritchard J (MSc Exercise Science, CSCS, RSCC, human performance specialist). Developing strength, "
             "power, and endurance in the Brazilian jiu jitsu athlete. NSCA Coach 2023;10(2), National Strength "
             "and Conditioning Association")
PRITCHARD_URL = ("https://www.nsca.com/contentassets/246f9b22016841e68ad57b43efe15f32/"
                 "coach-10.2.6-developing-strength-power-and-endurance-in-the-brazilian-jiu-jitsu-athlete.pdf")
LEEDALE = ("Leedale-Brown D (sports scientist and conditioning specialist). Strength Training and the Young "
           "Athlete, Part III. Squash Magazine, 2013-12-01")
BOYLE = ("Boyle M (strength and conditioning coach). New Functional Training for Sports, 2nd ed. Human Kinetics, "
         "2016, excerpt: Rotational throws")
AXEL = ("Axel TA, Crussemeyer JA, Young DE (Department of Kinesiology, California State University Long Beach), "
        "Dean K (Dean Sports Consultants). Field Test Performance of Junior Competitive Surf Athletes following a "
        "Core Strength Training Program. Int J Exerc Sci 2018;11(6):696-707")
WU = ("Wu C, Cheong M, Wang Y, Wang X, Zhang Q, Li M, Lei S (University of Macau; Shanghai University of Sport; "
      "Shanghai Jiao Tong University; Chinese University of Hong Kong). Impact of Functional Training on Functional "
      "Movement and Athletic Performance in College Dragon Boat Athletes. Int J Environ Res Public Health "
      "2023;20(5):3897, doi 10.3390/ijerph20053897")
RUTH = ("Ruth W (BS, MA, NSCA-CSCS). Strength Training for Scullers, supplemental handout. Craftsbury Sculling "
        "Center weekly webinars, 2020-08-12")
WORLD_RUGBY = ("World Rugby (governing body). Activate injury prevention programme, under 18 (16 to 18 years), "
               "level 2, part C. World Rugby Passport")
SMITH = ("Smith K (StrongFirst Certified Master Instructor). Your Journey to a Handstand Push-up, Part 3. "
         "StrongFirst, strongfirst.com")
HILDEBRAND = ("Hildebrand R (head coach, Team Florida at Skateworld, Tampa; coach of Mantia, Bowe and Swings). "
              "Training article, Inline Planet, 2 Nov 2007 (distilled)")
PENN_STATE = ("Smarsh D (Equine Extension Specialist, Associate Professor of Equine Science), Kocher A (Equine "
              "Extension Specialist, Instructor of Equine Science), McCann J (extension intern), Penn State "
              "Extension. Being a fit rider can help your horse")
STRENGTHLOG = ("Abelsson A (certified nutrition coach and bodybuilding specialist, four decades of training). "
               "Strength Training for Equestrians: Guide and Training Program, StrengthLog, strengthlog.com "
               "(distilled)")

# routine id -> (source citation, source url, [movements]). A movement with "at" is inserted at that
# position; the rest go to the end.
ADDITIONS = {
    2: (HORST, "https://trainingforclimbing.com/?p=1966", [
        dict(exercise_id=17, name="Reverse Wrist Curl", sets=3, reps="12", rest="30 sec",
             notes="Wrist extensor antagonist work. One light set, then two heavier ones (Hörst); reps are ours."),
    ]),
    45: (PRITCHARD, PRITCHARD_URL, [
        dict(exercise_id=64, name="Farmer's Carry", sets=3, reps="30 m per side", rest="60 sec",
             notes="One dumbbell at a time for grip and trunk. Dose from Pritchard, NSCA Coach 2023."),
    ]),
    206: (PRITCHARD, PRITCHARD_URL, [
        dict(exercise_id=1205, name="Dead Bug", sets=3, reps="8 per side", rest="30 sec",
             notes="Dose from Pritchard, NSCA Coach 2023."),
        dict(exercise_id=132, name="Side Plank", sets=3, reps="20 sec per side", rest="30 sec",
             notes="Pritchard prints a bench side plank at this dose; on the floor here for travel."),
        dict(exercise_id=486, name="Hollow Body Hold", sets=3, reps="20 sec", rest="30 sec",
             notes="Pritchard names the hollow hold; hold time is ours."),
    ]),
    213: (LEEDALE, "https://squashmagazine.com/?p=860", [
        dict(exercise_id=1032, name="Jump Rope", sets=2, reps="45 sec", rest="15 sec", at=2,
             notes="Dose from Leedale-Brown, Squash Magazine 2013."),
    ]),
    216: (BOYLE, "https://us.humankinetics.com/blogs/excerpt/rotational-throws", [
        dict(exercise_id=114, name="Medicine Ball Rotational Throw", sets=3, reps="8 per side", rest="90 sec",
             at=3, notes="Rotational throws for core and hip power (Boyle); sets and reps are ours."),
    ]),
    224: (AXEL, "https://pmc.ncbi.nlm.nih.gov/articles/PMC6033504/", [
        dict(exercise_id=50, name="Medicine Ball Slam", sets=3, reps="12", rest="60 sec",
             notes="Dose from Axel et al. 2018, a core program for junior competitive surfers."),
        dict(exercise_id=114, name="Medicine Ball Rotational Throw", sets=3, reps="8 per side", rest="90 sec",
             notes="Axel et al. 2018 print a seated rotational toss at 5 x 8 in the peaking week; 3 sets here."),
    ]),
    232: (WU, "https://pmc.ncbi.nlm.nih.gov/articles/PMC10002020/", [
        dict(exercise_id=114, name="Medicine Ball Rotational Throw", sets=3, reps="8 per side", rest="90 sec",
             at=3, notes="Wu et al. 2023 program medicine-ball throws with a 4 kg ball for dragon boat athletes; "
                         "the rotational form and the dose are ours."),
    ]),
    233: (RUTH, "https://www.craftsbury.com/s/Ruth_Strength_Training_for_Scullers_Supplemental.pdf", [
        dict(exercise_id=427, name="Prone Y-T-W-L Complex", sets=3, reps="10-12", rest="45 sec",
             notes="Ruth lists the YWT raise among pulling movements and doses assistance work at 2 to 4 sets "
                   "of 8 to 15."),
    ]),
    251: (WORLD_RUGBY, "https://passport.world.rugby/injury-prevention-and-risk-management/activate-programme/"
                       "under-18-age-16-18-years/level-2/part-c/", [
        dict(exercise_id=1051, name="Lunge (Bodyweight)", sets=3, reps="8 per side", rest="45 sec",
             notes="Step back into the lunge. World Rugby Activate prints 1 x 4 per side as a warm-up; "
                   "3 x 8 is ours."),
    ]),
    259: (SMITH, "https://www.strongfirst.com/journey-handstand-push-part-3/", [
        dict(exercise_id=20, name="Pike Push-Up", sets=3, reps="5-8", rest="90 sec", at=4,
             notes="The piked press step of a handstand push-up progression (Smith); sets and reps are ours."),
    ]),
    262: (HILDEBRAND, "https://www.inlineplanet.com/2007-11/training.html", [
        dict(exercise_id=52, name="Broad Jump", sets=3, reps="10", rest="90 sec",
             notes="Hildebrand starts power work at 1 x 10 and builds to 3 x 10 by week four."),
        dict(exercise_id=227, name="Lateral Lunge", sets=3, reps="10 per side", rest="60 sec",
             notes="Hildebrand's lateral squat weight shift; same build to 3 x 10."),
    ]),
    282: (PENN_STATE, "https://extension.psu.edu/being-a-fit-rider-can-help-your-horse", [
        dict(exercise_id=1058, name="Plank", sets=3, reps="30 sec", rest="30 sec",
             notes="Dose from Penn State Extension's rider fitness page."),
    ]),
    283: (STRENGTHLOG, "https://www.strengthlog.com/strength-training-for-equestrians/", [
        dict(exercise_id=132, name="Side Plank", sets=3, reps="30 sec per side", rest="30 sec",
             notes="Oblique work, both sides. Dose from StrengthLog's equestrian program."),
    ]),
}

RETIRE = (107, 279)


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    names_by_id = {e["id"]: e["name"] for e in load("exercises")}
    for rid, (_, _, moves) in ADDITIONS.items():
        for m in moves:
            if names_by_id.get(m["exercise_id"]) != m["name"]:
                raise SystemExit(f"CATALOG MISMATCH, nothing written: routine {rid} id {m['exercise_id']} is "
                                 f"{names_by_id.get(m['exercise_id'])!r}")

    routine_list = load("routines")
    routines = {r["id"]: r for r in routine_list}
    rows = load("routine_exercises")
    template = {k: None for k in rows[0]}
    for rid, (source, url, moves) in ADDITIONS.items():
        mine = sorted((x for x in rows if x["routine_id"] == rid), key=lambda x: x["position"])
        added = False
        for m in moves:
            if m["exercise_id"] in {x["exercise_id"] for x in mine}:
                print(f"skip (exists): {rid} {m['name']}")
                continue
            row = dict(template, id=max(x["id"] for x in rows) + 1, routine_id=rid,
                       exercise_id=m["exercise_id"], sets=m["sets"], reps=m["reps"], rest=m["rest"],
                       notes=m["notes"])
            at = m.get("at", len(mine) + 1) - 1
            mine.insert(min(at, len(mine)), row)
            rows.append(row)
            added = True
            print(f"added: {rid} {m['name']}")
        for i, x in enumerate(mine, 1):
            x["position"] = i
        if added and source not in (routines[rid]["source_name"] or ""):
            r = routines[rid]
            r["source_name"] = f"{r['source_name']}; {source}" if r["source_name"] else source
            r["source_url"] = r["source_url"] or url

    links = load("routine_sports")
    kept = [x for x in links if x["routine_id"] not in RETIRE]
    print(f"retired {len(links) - len(kept)} sport links from routines {RETIRE}")

    save("routines", routine_list)
    save("routine_exercises", rows)
    save("routine_sports", kept)


if __name__ == "__main__":
    main()
