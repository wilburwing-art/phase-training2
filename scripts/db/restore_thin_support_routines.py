#!/usr/bin/env python3
"""Re-source or retire the prehab, warm-up, mobility and recovery routines the 2026-05 prunes left thin.

Backlog 2026-11e 4.30. After 4.25 and 4.29, 32 routines whose goal the authored day path does not serve
held half or less of their 528e96b rows. Most lost stretches, CARs and mobility drills; ec8e738 pruned
the mobility, warm_up, recovery and flexibility modalities from the catalog, so no lost stretch comes back.
A row comes back only as a catalog exercise a source names (one search pass per routine, at the Phase 4
source standard). Each row's note says whether the dose is the source's or ours.

- 19 routines get rows from a source. 16 end above half their 528e96b count; 12, 201 and 281 stay thin
  and the backlog item records why.
- 13 routines described as stretch or mobility flows are retired from their sports (the 4.29 rule for 107).

Idempotent: a movement the routine already lists is skipped, and retiring removes only existing links.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

HORST = ("Hörst E (climbing coach, author of Training for Climbing). Training the Wrist Stabilizers (2016, rev. "
         "2022); Treating Climber's Elbow, Rehab and Prehab Protocol (2025). trainingforclimbing.com")
HORST_URL = "https://trainingforclimbing.com/training-the-wrist-stabilizers/"
HABETS = ("Habets B, van Cingel REH, Backx FJG, Huisstede BMA (Sports Medicine Nijmegen; University Medical Center "
          "Utrecht). Alfredson versus Silbernagel exercise therapy in chronic midportion Achilles tendinopathy: study "
          "protocol for a randomized controlled trial. BMC Musculoskelet Disord 2017;18:296")
HABETS_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC5504829"
WILK = ("Wilk KE (PT, DPT, FAPTA), Lupowitz LG, Arrigo CA. The Youth Throwers Ten Exercise Program. "
        "Int J Sports Phys Ther 2021;16(6):1387-1395")
WILK_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC8637265"
TOVIN = ("Tovin BJ (DPT, MMSc, SCS, ATC, FAAOMPT). Prevention and Treatment of Swimmer's Shoulder. "
         "N Am J Sports Phys Ther 2006;1(4):166-175")
TOVIN_URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC2953356"
BARNHART = ("Barnhart M (MA, CSCS, Division I strength and conditioning coach). Neck Training 101: Simple and "
            "Effective. elitefts.com training blog")
BARNHART_URL = "https://www.elitefts.com/blogs/training/neck-training-101-simple-and-effective"
MCGILL = ("McGill S (PhD, Spine Biomechanics, University of Waterloo). Core Training: Evidence Translating to Better "
          "Performance and Injury Prevention. Strength Cond J 2010;32(3):33-46")
MCGILL_URL = ("https://www.backfitpro.com/medical-scientific-articles/2010/"
              "[70]McGill,S.M.(2010)Core-training[J.Strength-and-Condit.].pdf")
SOLIGARD = ("Soligard T, Myklebust G, Steffen K, Holme I, Silvers H, Bizzini M, Junge A, Dvorak J, Bahr R, Andersen TE "
            "(Oslo Sports Trauma Research Center; FIFA Medical Assessment and Research Centre). Comprehensive warm-up "
            "programme to prevent injuries in young female footballers: cluster randomised controlled trial. "
            "BMJ 2008;337:a2469")
SOLIGARD_URL = "https://doi.org/10.1136/bmj.a2469"
CATHRALL = ("Cathrall C (MSEd, CSCS). Methods for Screening and Preventing Common Injuries in Division I Basketball "
            "Players. NSCA Coach 2016;3(1):34-42, National Strength and Conditioning Association")
CATHRALL_URL = ("https://nsca.com/contentassets/9dab08fc28274f3ba1d76af31bbbe40b/"
                "coach3.1-screening_and_preventing_common_injuries_in_division_i_basketball_players.pdf")
ACTIVATE = ("World Rugby (governing body). Activate injury prevention exercise programme, adult programme "
            "(undated PDF)")
ACTIVATE_URL = "https://passport.world.rugby/media/q4nnirxr/activate_adult_master_layout_a4-smallest-file-size.pdf"
UHAN = ("Uhan J (MS Kinesiology, DPT, CFMT, USATF Level II coach). Getting Warmer: Uhan's Four-Step Warm-Up "
        "Routine. iRunFar, Stay the Course column, 2020-12-08")
UHAN_URL = "https://www.irunfar.com/getting-warmer-uhans-four-step-warm-up-routine"


def mv(exercise_id, name, sets, reps, notes, rest=None, duration=None):
    return dict(exercise_id=exercise_id, name=name, sets=sets, reps=reps, rest=rest, duration=duration, notes=notes)


ADDITIONS = {
    12: (HORST, HORST_URL, [
        mv(302, "Plate Pinch Hold", 3, None, "Wide pinch, wrist extended, straight arm. Dose from Hörst.",
           rest="30 sec", duration="10 sec"),
        mv(4, "Lock-Off Hold (90°)", 3, None, "Neutral-grip mid-range hold. Dose from Hörst.", duration="15-20 sec"),
    ]),
    35: (HABETS, HABETS_URL, [
        mv(112, "Standing Calf Raise", 3, "15", "Silbernagel-arm two-leg then one-leg heel raise. Dose from Habets."),
    ]),
    75: (WILK, WILK_URL, [
        mv(17, "Reverse Wrist Curl", 2, "10", "Wrist extension for fall-on-hand resilience. Dose from Wilk; the "
           "program is for throwers, not snowboarders."),
        mv(979, "Wrist Curl (Dumbbell)", 2, "10", "Wrist flexion. Dose from Wilk; thrower program."),
    ]),
    91: (TOVIN, TOVIN_URL, [
        mv(427, "Prone Y-T-W-L Complex", 2, "10-12", "Prone TYI for scapular control. Tovin prints no dose; ours."),
        mv(343, "Prone T Raise", 2, "10-12", "Prone horizontal abduction. Tovin prints no dose; ours."),
    ]),
    201: (BARNHART, BARNHART_URL, [
        mv(301, "Neck Harness Extension (Four-Way)", 3, "15-30", "Harness extension and lateral flexion. Dose from "
           "Barnhart.", rest="45 sec"),
        mv(121, "Neck Bridge (Wrestler's Bridge)", 1, None, "Bridge progression, start on hands. Dose from Barnhart.",
           duration="30-60 sec"),
    ]),
    231: (MCGILL, MCGILL_URL, [
        mv(1201, "Bird Dog", 3, "6", "10 sec holds per rep, McGill's. Sets and reps ours."),
        mv(132, "Side Plank", 3, "6 per side", "10 sec holds per rep, McGill's. Sets and reps ours."),
    ]),
    239: (WILK, WILK_URL, [
        mv(546, "Dumbbell Lateral Raise", 2, "10", "Raise to 90 degrees, no higher. Dose from Wilk."),
    ]),
    280: (WILK, WILK_URL, [
        mv(979, "Wrist Curl (Dumbbell)", 2, "10", "Pairs with the reverse wrist curl for the elbow. Dose from Wilk."),
    ]),
    292: (MCGILL, MCGILL_URL, [
        mv(1201, "Bird Dog", 3, "6", "10 sec holds per rep, McGill's. Sets and reps ours."),
    ]),
    81: (MCGILL, MCGILL_URL, [
        mv(1201, "Bird Dog", 3, "6", "10 sec holds per rep, McGill's. Sets and reps ours."),
    ]),
    235: (SOLIGARD, SOLIGARD_URL, [
        mv(102, "Nordic Hamstring Curl", 1, "7-10", "FIFA 11+ Nordic lower. Dose from Soligard."),
        mv(128, "Single-Leg Squat to Box", 2, "10 per leg", "FIFA 11+ one-leg squat, knee over toes. Dose from "
           "Soligard."),
        mv(132, "Side Plank", 3, None, "FIFA 11+ side plank. Dose from Soligard.", duration="20-30 sec per side"),
    ]),
    238: (CATHRALL, CATHRALL_URL, [
        mv(128, "Single-Leg Squat to Box", 2, "8-10 per leg", "Cathrall's pistol squat on bench. Dose ours."),
        mv(494, "Depth Landing (No Rebound)", 2, "5", "Cathrall's drop landing, hold 2 counts. Dose ours."),
        mv(108, "Single-Leg Romanian Deadlift", 2, "8-10 per leg", "Named by Cathrall. Dose ours."),
    ]),
    244: (ACTIVATE, ACTIVATE_URL, [
        mv(301, "Neck Harness Extension (Four-Way)", 1, "1 per direction", "Activate prints hand-resisted "
           "isometrics in four directions; the harness is our stand-in. Dose from Activate.",
           duration="15 sec per direction"),
        mv(102, "Nordic Hamstring Curl", 1, "5", "Dose from Activate."),
        mv(233, "Tuck Jump", 1, "2", "Forward tuck jumps over 15 m. Dose from Activate."),
    ]),
    245: (SOLIGARD, SOLIGARD_URL, [
        mv(102, "Nordic Hamstring Curl", 1, "3-5", "FIFA 11+ level 1, sub-max for over-40 players. Dose from "
           "Soligard."),
        mv(132, "Side Plank", 3, None, "FIFA 11+ side plank. Dose from Soligard.", duration="20-30 sec per side"),
        mv(1051, "Lunge (Bodyweight)", 2, None, "FIFA 11+ walking lunges. Dose from Soligard.", duration="30 sec"),
    ]),
    246: (SOLIGARD, SOLIGARD_URL, [
        mv(1051, "Lunge (Bodyweight)", 2, None, "FIFA 11+ walking lunges. Dose from Soligard.", duration="30 sec"),
        mv(230, "Squat Jump (Counter-Movement)", 2, None, "FIFA 11+ vertical jumps. Dose from Soligard.",
           duration="30 sec"),
    ]),
    247: (CATHRALL, CATHRALL_URL, [
        mv(128, "Single-Leg Squat to Box", 2, "6-8 per leg", "Cathrall uses the pistol squat on bench as "
           "activation. Dose ours."),
    ]),
    260: (ACTIVATE, ACTIVATE_URL, [
        mv(613, "Pogo Hops (Ankle Stiffness)", 2, "8 per leg", "Single-leg pogo jumps. Dose from Activate (a rugby "
           "programme)."),
    ]),
    32: (UHAN, UHAN_URL, [
        mv(694, "B-Skip Drill", 3, None, "Dose from Uhan.", duration="10 m"),
        mv(227, "Lateral Lunge", 3, None, "Uhan's side lunge. Dose from Uhan.", duration="10 m"),
        mv(705, "Race-Pace Strides", 1, "3-6 strides", "Build-up strides, 10 sec or less. Dose from Uhan.",
           rest="30-60 sec walk"),
    ]),
}

# Described as stretch, CARs or mobility flows; the catalog holds no such rows since ec8e738.
RETIRE = (4, 42, 51, 55, 72, 84, 93, 108, 214, 226, 270, 293, 294)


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
                       duration=m["duration"], notes=m["notes"])
            mine.append(row)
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
