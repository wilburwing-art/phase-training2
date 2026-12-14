#!/usr/bin/env python3
"""Distill standard hypertrophy and strength-endurance programming into coach.db.

Adds 8 hypertrophy routines and 4 endurance routines tagged to `general-fitness`
only, so a size or endurance training focus (program quality 2.1) has content to
serve. Every routine clears the serving filter in `CoachDatabase.authoredRoutineIds`:
duration_minutes >= 25, 3 or more exercises, goal hypertrophy or endurance.

Only existing exercises.json rows are used. Idempotent: the script removes its
own routines (by slug) and their routine_exercises / routine_sports rows before
appending, so a second run changes nothing.

Run:  python3 scripts/db/distill_general_size_endurance.py   (then scripts/db/build_db.py)
"""

import json
import re
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

GENERAL_FITNESS_SPORT_ID = 755
STAMP = "2026-12-14 00:00:00"

HYP_SOURCE = ("Hypertrophy, {split}: compound then isolation, 6-12 and 10-20 rep bands, "
              "1-3 RIR (Phase Training distillation of standard bodybuilding programming, 2026-12-14)")
END_SOURCE = ("Strength-endurance, {split}: 12-20 rep or timed stations, 30-60 s rest "
              "(Phase Training distillation of standard circuit programming, 2026-12-14)")

# Row: (exercise_id, sets, reps, rest, duration, superset_group, note, sets_by_week)
# Hypertrophy notes name effort as reps in reserve (RIR).
COMPOUND = "Leave 1-2 reps in reserve (RIR 1-2). Control the lowering."
ISOLATION = "Leave 1-2 reps in reserve (RIR 1-2). Last set can go to RIR 0-1."
LIGHT = "Leave 2-3 reps in reserve (RIR 2-3). Maintenance volume, no grinding."

ROUTINES = [
    # ---- hypertrophy ----
    dict(
        name="Full Body Size, Machines and Cables",
        description="A full-body session on machines and cables. Big movements first, then arms and hamstrings. Steady loads you can repeat, good for building muscle without a spotter.",
        goal="hypertrophy", difficulty="beginner", phase="off_season", duration_minutes=45,
        frequency="2-3x/week", environment="gym", time_commitment="45 min",
        ideal_schedule="non-consecutive days",
        notes="Add a rep each week until the top of the range on every set, then add load. Rest 60-120 s.",
        source_name=HYP_SOURCE.format(split="full-body split"),
        tags=["general-fitness", "hypertrophy", "off-season", "full-body", "gym"],
        rows=[
            (931, 3, "8-12", "2 min", None, None, COMPOUND, None),
            (1113, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (925, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (1124, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (1075, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (935, 3, "10-15", "60 sec", None, None, ISOLATION, None),
            (953, 3, "12-15", "60 sec", None, None, ISOLATION, None),
            (952, 3, "12-15", "60 sec", None, None, ISOLATION, None),
        ],
    ),
    dict(
        name="Upper Body Size, Dumbbells",
        description="An upper-body session with dumbbells only. Presses and rows first, then shoulders, rear delts and arms. Works anywhere you have a pair of adjustable dumbbells.",
        goal="hypertrophy", difficulty="intermediate", phase="off_season", duration_minutes=45,
        frequency="2x/week", environment="home", time_commitment="45 min",
        ideal_schedule="pair with a lower-body day, two days apart",
        notes="Pick a load that leaves 1-3 reps in reserve on every set. Rest 60-120 s.",
        source_name=HYP_SOURCE.format(split="upper/lower split, upper day"),
        tags=["general-fitness", "hypertrophy", "off-season", "upper-body", "dumbbells", "home"],
        rows=[
            (313, 3, "8-12", "2 min", None, None, COMPOUND, None),
            (1122, 3, "8-12", "2 min", None, None, COMPOUND, None),
            (15, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (10, 3, "10-12", "90 sec", None, None, COMPOUND + " Each side.", None),
            (546, 3, "12-20", "60 sec", None, None, ISOLATION, None),
            (344, 3, "12-20", "60 sec", None, None, ISOLATION, None),
            (948, 3, "10-15", "60 sec", None, None, ISOLATION, None),
            (23, 3, "10-15", "60 sec", None, None, ISOLATION, None),
        ],
    ),
    dict(
        name="Lower Body Size, Barbell and Machines",
        description="A lower-body session built on a squat and a hinge, finished with machine work for quads, hamstrings and calves. Pairs with an upper-body day.",
        goal="hypertrophy", difficulty="intermediate", phase="base", duration_minutes=47,
        frequency="2x/week", environment="gym", time_commitment="47 min",
        ideal_schedule="pair with an upper-body day, two days apart",
        notes="Squat and hinge sets stay at RIR 1-3. Rest 90-120 s on the big lifts, 60 s on the rest.",
        source_name=HYP_SOURCE.format(split="upper/lower split, lower day"),
        tags=["general-fitness", "hypertrophy", "base", "lower-body", "gym"],
        rows=[
            (57, 4, "6-10", "2 min", None, None, COMPOUND, None),
            (58, 3, "8-10", "2 min", None, None, COMPOUND, None),
            (931, 3, "10-12", "90 sec", None, None, COMPOUND, None),
            (101, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (933, 3, "12-15", "60 sec", None, None, ISOLATION, None),
            (934, 3, "10-15", "60 sec", None, None, ISOLATION, None),
            (1182, 3, "12-20", "60 sec", None, None, ISOLATION, None),
            (973, 3, "12-15", "60 sec", None, None, ISOLATION, None),
        ],
    ),
    dict(
        name="Full Body Size, Bodyweight and Bands",
        description="A full-body session with no gym: bands, a doorway towel and your own weight. Slow lowering and high effort make the sets count.",
        goal="hypertrophy", difficulty="beginner", phase="base", duration_minutes=45,
        frequency="3x/week", environment="home", time_commitment="45 min",
        ideal_schedule="non-consecutive days",
        notes="Take 3 seconds to lower each rep and stop with 1-3 reps in reserve. Rest 60-90 s. Anchor the band at the bottom of a door for the pushdowns.",
        source_name=HYP_SOURCE.format(split="full-body split"),
        tags=["general-fitness", "hypertrophy", "base", "full-body", "bodyweight", "bands", "home"],
        rows=[
            (1086, 3, "10-12", "90 sec", None, None, COMPOUND, None),
            (13, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (1185, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (1051, 3, "10-12", "90 sec", None, None, COMPOUND + " Each leg.", None),
            (1093, 3, "10-12", "90 sec", None, None, COMPOUND, None),
            (20, 3, "6-10", "90 sec", None, None, COMPOUND, None),
            (21, 3, "15-20", "60 sec", None, None, ISOLATION, None),
            (1142, 3, "12-15", "60 sec", None, None, ISOLATION, None),
        ],
    ),
    dict(
        name="Push Day Size, Barbell and Cable",
        description="A push day for chest, shoulders and triceps. Barbell presses first, then dips, cable fly and lateral raises. Sets build across the block.",
        goal="hypertrophy", difficulty="advanced", phase="build", duration_minutes=47,
        frequency="2x/week", environment="gym", time_commitment="47 min",
        ideal_schedule="push, pull and legs across the week",
        notes="The main presses add a set from week 3. Keep RIR at 1-2 and rest 90-120 s on presses.",
        source_name=HYP_SOURCE.format(split="push/pull/legs split, push day"),
        tags=["general-fitness", "hypertrophy", "build", "push", "gym"],
        rows=[
            (900, 3, "6-10", "2 min", None, None, COMPOUND, [3, 3, 4, 4]),
            (904, 3, "6-10", "2 min", None, None, COMPOUND, [3, 3, 4, 4]),
            (901, 3, "8-10", "90 sec", None, None, COMPOUND, None),
            (16, 3, "8-12", "90 sec", None, None, COMPOUND, None),
            (1120, 3, "12-15", "60 sec", None, None, ISOLATION, None),
            (958, 4, "12-20", "60 sec", None, None, ISOLATION, None),
            (1108, 3, "10-15", "60 sec", None, None, ISOLATION, None),
            (955, 3, "10-15", "60 sec", None, None, ISOLATION, None),
        ],
    ),
    dict(
        name="Pull Day Size, Barbell and Cable",
        description="A pull day for back, rear delts and biceps. Rows and weighted pull-ups first, then a hinge, then cable and curl work. Sets build across the block.",
        goal="hypertrophy", difficulty="advanced", phase="build", duration_minutes=46,
        frequency="2x/week", environment="gym", time_commitment="46 min",
        ideal_schedule="push, pull and legs across the week",
        notes="The first two lifts add a set from week 3. Keep RIR at 1-2 and rest 90-120 s on the heavy pulls.",
        source_name=HYP_SOURCE.format(split="push/pull/legs split, pull day"),
        tags=["general-fitness", "hypertrophy", "build", "pull", "gym"],
        rows=[
            (927, 3, "6-10", "2 min", None, None, COMPOUND, [3, 3, 4, 4]),
            (1, 3, "6-10", "2 min", None, None, COMPOUND, [3, 3, 4, 4]),
            (58, 3, "8-10", "2 min", None, None, COMPOUND, None),
            (1074, 3, "10-12", "90 sec", None, None, COMPOUND, None),
            (963, 3, "10-15", "60 sec", None, None, ISOLATION, None),
            (960, 3, "12-20", "60 sec", None, None, ISOLATION, None),
            (946, 3, "8-12", "60 sec", None, None, ISOLATION, None),
            (1137, 3, "12-15", "60 sec", None, None, ISOLATION, None),
        ],
    ),
    dict(
        name="Full Body Size Maintenance, Barbell and Machines",
        description="A shorter full-body session that holds your size in season. Five big lifts at two to three sets each, with a little shoulder and arm work to finish.",
        goal="hypertrophy", difficulty="intermediate", phase="maintenance", duration_minutes=35,
        frequency="1-2x/week", environment="gym", time_commitment="35 min",
        ideal_schedule="away from your hardest sport days",
        notes="Lower volume on purpose: 2-3 sets, RIR 2-3. The goal is to keep what you built while sport takes the energy.",
        source_name=HYP_SOURCE.format(split="full-body split, maintenance volume"),
        tags=["general-fitness", "hypertrophy", "maintenance", "in-season", "full-body", "gym"],
        rows=[
            (57, 3, "6-10", "2 min", None, None, LIGHT, None),
            (900, 3, "6-10", "2 min", None, None, LIGHT, None),
            (8, 3, "8-10", "90 sec", None, None, LIGHT, None),
            (1075, 2, "8-12", "90 sec", None, None, LIGHT, None),
            (934, 2, "10-15", "60 sec", None, None, LIGHT, None),
            (546, 2, "12-20", "60 sec", None, None, LIGHT, None),
            (948, 2, "10-15", "60 sec", None, None, LIGHT, None),
        ],
    ),
    dict(
        name="Full Body Size Maintenance, Dumbbells",
        description="A shorter full-body dumbbell session that holds your size in season. Squat, press, row and hinge, then light shoulder, arm and calf work.",
        goal="hypertrophy", difficulty="intermediate", phase="maintenance", duration_minutes=36,
        frequency="1-2x/week", environment="home", time_commitment="36 min",
        ideal_schedule="away from your hardest sport days",
        notes="Lower volume on purpose: 2-3 sets, RIR 2-3. The goal is to keep what you built while sport takes the energy.",
        source_name=HYP_SOURCE.format(split="full-body split, maintenance volume"),
        tags=["general-fitness", "hypertrophy", "maintenance", "in-season", "full-body", "dumbbells", "home"],
        rows=[
            (60, 3, "8-12", "90 sec", None, None, LIGHT, None),
            (313, 3, "8-12", "90 sec", None, None, LIGHT, None),
            (1122, 3, "8-12", "90 sec", None, None, LIGHT, None),
            (1171, 3, "8-12", "90 sec", None, None, LIGHT, None),
            (15, 2, "8-12", "60 sec", None, None, LIGHT, None),
            (546, 2, "12-20", "60 sec", None, None, LIGHT, None),
            (948, 2, "10-15", "60 sec", None, None, LIGHT, None),
            (1180, 2, "12-20", "60 sec", None, None, LIGHT, None),
        ],
    ),
    # ---- endurance ----
    dict(
        name="Bodyweight Endurance Circuit",
        description="Two circuits of four stations, three rounds each, with short rests. Builds the ability to keep working when you are tired. No equipment needed.",
        goal="endurance", difficulty="beginner", phase="off_season", duration_minutes=30,
        frequency="2x/week", environment="home", time_commitment="30 min",
        ideal_schedule="non-consecutive days",
        notes="Move through each station with no rest, then rest 30 seconds before the next. Pace it so the last round matches the first.",
        source_name=END_SOURCE.format(split="two bodyweight circuits"),
        tags=["general-fitness", "endurance", "off-season", "circuit", "bodyweight", "home"],
        rows=[
            (1088, 3, "15-20", "30 sec", None, 1, "Circuit A, station 1. Steady pace, full depth.", None),
            (13, 3, "12-15", "30 sec", None, 1, "Circuit A, station 2. Drop to knees if form slips.", None),
            (1185, 3, "12-15", "30 sec", None, 1, "Circuit A, station 3.", None),
            (1058, 3, None, "30 sec", "40 sec", 1, "Circuit A, station 4. Hold a straight line.", None),
            (1051, 3, "12-15", "30 sec", None, 2, "Circuit B, station 1. Each leg.", None),
            (1020, 3, "15-20", "30 sec", None, 2, "Circuit B, station 2. Squeeze at the top.", None),
            (216, 3, "10-12", "30 sec", None, 2, "Circuit B, station 3. Slow it down before you drop form.", None),
            (1035, 3, None, "30 sec", "40 sec", 2, "Circuit B, station 4. Easy breathing pace.", None),
        ],
    ),
    dict(
        name="Gym Endurance Circuit, Machines and Cables",
        description="Two circuits of four stations on machines, cables and the rower. Light loads, high reps and short rests build work capacity under fatigue.",
        goal="endurance", difficulty="intermediate", phase="base", duration_minutes=40,
        frequency="2x/week", environment="gym", time_commitment="40 min",
        ideal_schedule="non-consecutive days",
        notes="Pick loads you can move for the full rep range with 2-3 reps left. Rest 45 seconds between stations.",
        source_name=END_SOURCE.format(split="two gym circuits"),
        tags=["general-fitness", "endurance", "base", "circuit", "gym"],
        rows=[
            (1070, 3, "15-20", "45 sec", None, 1, "Circuit A, station 1.", None),
            (9, 3, "15", "45 sec", None, 1, "Circuit A, station 2.", None),
            (1113, 3, "15", "45 sec", None, 1, "Circuit A, station 3.", None),
            (1068, 3, None, "45 sec", "60 sec", 1, "Circuit A, station 4. Steady pull, strong legs.", None),
            (1052, 3, "12-15", "45 sec", None, 2, "Circuit B, station 1. Each leg.", None),
            (925, 3, "12-15", "45 sec", None, 2, "Circuit B, station 2.", None),
            (1075, 3, "12-15", "45 sec", None, 2, "Circuit B, station 3.", None),
            (973, 3, "15-20", "45 sec", None, 2, "Circuit B, station 4.", None),
        ],
    ),
    dict(
        name="Dumbbell Endurance Circuit",
        description="Two circuits of four stations with a pair of dumbbells. Squats, presses, rows and carries at a pace that keeps your heart rate up.",
        goal="endurance", difficulty="intermediate", phase="build", duration_minutes=35,
        frequency="2x/week", environment="home", time_commitment="35 min",
        ideal_schedule="non-consecutive days",
        notes="Use a moderate load and keep 2-3 reps in reserve. Rest 45 seconds between stations and a minute between circuits.",
        source_name=END_SOURCE.format(split="two dumbbell circuits"),
        tags=["general-fitness", "endurance", "build", "circuit", "dumbbells", "home"],
        rows=[
            (60, 3, "15", "45 sec", None, 1, "Circuit A, station 1.", None),
            (1122, 3, "12-15", "45 sec", None, 1, "Circuit A, station 2.", None),
            (15, 3, "12-15", "45 sec", None, 1, "Circuit A, station 3.", None),
            (64, 3, None, "45 sec", "40 sec", 1, "Circuit A, station 4. Tall posture, short steps.", None),
            (945, 3, "12", "45 sec", None, 2, "Circuit B, station 1. Each leg.", None),
            (313, 3, "15", "45 sec", None, 2, "Circuit B, station 2.", None),
            (1171, 3, "15", "45 sec", None, 2, "Circuit B, station 3.", None),
            (970, 3, "20", "45 sec", None, 2, "Circuit B, station 4. Total touches.", None),
        ],
    ),
    dict(
        name="Kettlebell and Bodyweight Conditioning Circuit",
        description="A shorter, harder circuit for in season: kettlebell swings and thrusters, pull-ups, battle ropes and lunges. Keeps your engine up without much soreness.",
        goal="endurance", difficulty="advanced", phase="maintenance", duration_minutes=25,
        frequency="1x/week", environment="gym", time_commitment="25 min",
        ideal_schedule="away from your hardest sport days",
        notes="Two rounds of each circuit are the minimum; stop at three. Rest 30 seconds between stations. Stay smooth, not fast.",
        source_name=END_SOURCE.format(split="two kettlebell and bodyweight circuits"),
        tags=["general-fitness", "endurance", "maintenance", "in-season", "circuit", "gym"],
        rows=[
            (61, 3, "20", "30 sec", None, 1, "Circuit A, station 1. Hips drive the swing.", None),
            (1098, 3, "12-15", "30 sec", None, 1, "Circuit A, station 2.", None),
            (922, 3, "8-12", "30 sec", None, 1, "Circuit A, station 3. Stop a rep short of failure.", None),
            (986, 3, None, "30 sec", "40 sec", 2, "Circuit B, station 1. Steady waves.", None),
            (1207, 3, "15-20", "30 sec", None, 2, "Circuit B, station 2.", None),
            (943, 3, "12-15", "30 sec", None, 2, "Circuit B, station 3. Each leg.", None),
        ],
    ),
]


def load(name):
    return json.load((SOURCE / f"{name}.json").open())


def save(name, rows):
    with (SOURCE / f"{name}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def slugify(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


def seconds(text):
    m = re.search(r"(\d+)\s*(min|sec)", text or "")
    if not m:
        return 0
    return int(m.group(1)) * (60 if m.group(2) == "min" else 1)


def work_seconds(reps, duration):
    if duration:
        return seconds(duration)
    top = max(int(n) for n in re.findall(r"\d+", reps))
    return 10 + 3 * top


def minutes_in_the_work(routine):
    """Sum of sets x (work + rest), in minutes."""
    total = 0
    for (_, sets, reps, rest, duration, _, _, _) in routine["rows"]:
        total += sets * (work_seconds(reps, duration) + seconds(rest))
    return total / 60


def app_minutes(routine):
    """The app's own estimate: 90 s per set."""
    return sum(r[1] for r in routine["rows"]) * 90 / 60


def main():
    exercises = {e["id"] for e in load("exercises")}
    routines = load("routines")
    routine_exercises = load("routine_exercises")
    routine_sports = load("routine_sports")

    slugs = {slugify(r["name"]) for r in ROUTINES}
    ours = {r["id"] for r in routines if r["slug"] in slugs}
    routines = [r for r in routines if r["id"] not in ours]
    routine_exercises = [r for r in routine_exercises if r["routine_id"] not in ours]
    routine_sports = [r for r in routine_sports if r["routine_id"] not in ours]

    clash = [s for s in slugs if any(r["slug"] == s for r in routines)]
    assert not clash, clash

    template_re = {k: None for k in routine_exercises[0].keys()}
    template_r = {k: None for k in routines[0].keys()}

    rid = max(r["id"] for r in routines) + 1
    next_re = max(r["id"] for r in routine_exercises) + 1

    for spec in ROUTINES:
        assert spec["duration_minutes"] >= 25 and len(spec["rows"]) >= 3
        ids = [r[0] for r in spec["rows"]]
        assert len(set(ids)) == len(ids), f"repeat in {spec['name']}"
        missing = [i for i in ids if i not in exercises]
        assert not missing, (spec["name"], missing)
        real = minutes_in_the_work(spec)
        assert abs(real - spec["duration_minutes"]) <= 10, (spec["name"], real)

        row = dict(template_r)
        row.update(
            id=rid, name=spec["name"], slug=slugify(spec["name"]), description=spec["description"],
            goal=spec["goal"], difficulty=spec["difficulty"], phase=spec["phase"],
            duration_minutes=spec["duration_minutes"], frequency=spec["frequency"],
            environment=spec["environment"], time_commitment=spec["time_commitment"],
            ideal_schedule=spec["ideal_schedule"], notes=spec["notes"],
            source_name=spec["source_name"], source_url=None, tags=json.dumps(spec["tags"]),
            created_at=STAMP, updated_at=STAMP,
        )
        routines.append(row)
        routine_sports.append({"routine_id": rid, "sport_id": GENERAL_FITNESS_SPORT_ID})

        for pos, (ex_id, sets, reps, rest, duration, group, note, by_week) in enumerate(spec["rows"], start=1):
            x = dict(template_re)
            x.update(id=next_re, routine_id=rid, exercise_id=ex_id, position=pos,
                     superset_group=group, sets=sets, reps=reps, rest=rest, duration=duration,
                     notes=note, sets_by_week=by_week)
            routine_exercises.append(x)
            next_re += 1
        print(f"{rid} {spec['goal']:11} {spec['phase']:12} {spec['difficulty']:12} "
              f"{spec['environment']:5} d={spec['duration_minutes']} work+rest={real:.0f} app={app_minutes(spec):.0f} "
              f"{spec['name']}")
        rid += 1

    save("routines", routines)
    save("routine_exercises", routine_exercises)
    save("routine_sports", routine_sports)


if __name__ == "__main__":
    main()
