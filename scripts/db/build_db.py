#!/usr/bin/env python3
"""Build coach.db from db/source/*.json files.

Single source of truth for the bundled SQLite. Edit the JSON files in
db/source/, run this script, commit both the JSON diff AND the regenerated
coach.db. Pure Python stdlib — no third-party deps so it runs anywhere with
Python 3.

Order matters for the 14 tables we kept. Parents go in first (lookup tables),
relations after. Foreign keys aren't enforced at runtime by the iOS app but
we still respect the dependency order for cleanliness.

Tables that were in the old server-product bundle (chat_*, coach_quality_*,
user_*, daily_sessions, exercise_logs, session_swaps, weekly_plans,
idempotency_cache, adjustment_log, adjustment_trigger_types) are
intentionally NOT in the TABLES list — they get dropped.
"""

import json
import shutil
import sqlite3
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIR = REPO_ROOT / "db" / "source"
SCHEMA_FILE = SOURCE_DIR / "_schema.sql"
DEST_DB = REPO_ROOT / "db" / "coach.db"
APP_DB = REPO_ROOT / "PhaseTraining" / "Resources" / "coach.db"

# Load order matters: parents (lookup tables) before relations.
TABLES = [
    # Lookups
    "movement_patterns",
    "muscle_groups",
    "equipment",
    "common_injuries",
    "sport_categories",
    "sport_recovery_profiles",
    # Exercise records
    "exercises",
    "exercise_aliases",
    # Exercise relations
    "exercise_equipment",
    "exercise_muscles",
    "exercise_movement_patterns",
    "exercise_substitutions",
    "exercise_injury_relevance",
    "exercise_sport_relevance",
    # Season-aware generator (curated movement pool over the catalog)
    "sport_movements",
    # Workout generator (vetted movements per session slot)
    "slot_movements",
    "slot_fallbacks",
    "session_templates",
    "session_template_slots",
    # Cross-domain
    "injury_sport_prevalence",
    # Routines
    "routines",
    "routine_exercises",
    "routine_sports",
]

# Columns that store JSON arrays in the DB. We keep them as native lists in
# the source JSON for diff-friendliness, then re-encode on insert.
JSON_ARRAY_COLUMNS = {
    ("exercises", "cues"),
    ("sport_categories", "common_injuries"),
    ("sport_recovery_profiles", "primary_fatigue_type"),
    ("sport_recovery_profiles", "muscles_loaded"),
    ("sport_recovery_profiles", "avoid_before_session"),
    ("exercise_sport_relevance", "season_emphasis"),
    ("sport_movements", "demands"),
    ("sport_movements", "allowed_phases"),
    ("sport_movements", "allowed_variants"),
    ("routine_exercises", "reps_by_week"),
    ("routine_exercises", "sets_by_week"),
    ("session_template_slots", "fallback_kinds"),
}


def renamed_without_alias(shipped_db, source_dir):
    """Exercises whose name changed since the shipped coach.db, with no alias
    row keeping the old name.

    The app keys a user's history by exercise NAME: previous sets, PRs,
    affinities and swap counts (session_exercises has no exercise_id). A
    rename therefore splits a user's history in two and resets their PRs for
    that lift. scripts/rename-exercises.sh renamed 39 at once with nothing to
    stop it. Keeping the old name as an exercise_aliases row at least keeps
    it searchable and resolvable (ExerciseLookupCache walks aliases); the
    history split itself needs the name-keyed lookups made alias-aware.

    Returns a list of (exercise_id, old_name, new_name).
    """
    if not Path(shipped_db).exists():
        return []
    conn = sqlite3.connect(shipped_db)
    try:
        old = dict(conn.execute("SELECT id, name FROM exercises").fetchall())
    finally:
        conn.close()
    new = {r["id"]: r["name"] for r in json.loads((Path(source_dir) / "exercises.json").read_text())}
    aliases = {(a["exercise_id"], a["alias"].lower())
               for a in json.loads((Path(source_dir) / "exercise_aliases.json").read_text())}
    return [(i, old[i], new[i]) for i in sorted(old)
            if i in new and old[i] != new[i] and (i, old[i].lower()) not in aliases]


# Columns the app shows to the user. The house style has no em or en dashes
# in anything a person reads, so a build that finds one stops. Names are left
# alone on purpose: a rename splits a user's history (see renamed_without_alias).
DASH_FREE_COLUMNS = {
    "exercises": ["description", "instructions", "cues", "time_efficient_variation",
                  "age_considerations", "desk_worker_notes", "regression"],
    "routines": ["description", "notes"],
    "routine_exercises": ["notes"],
    "exercise_substitutions": ["notes"],
    "exercise_injury_relevance": ["notes"],
    "injury_sport_prevalence": ["notes"],
    "sport_movements": ["injury_caution"],
    "sport_recovery_profiles": ["notes", "ideal_supplement_timing"],
}


def dashes_in_user_text():
    found = []
    for table, cols in DASH_FREE_COLUMNS.items():
        path = SOURCE_DIR / f"{table}.json"
        if not path.exists():
            continue
        for row in json.loads(path.read_text()):
            for c in cols:
                v = row.get(c)
                for text in (v if isinstance(v, list) else [v]):
                    if isinstance(text, str) and ("\u2014" in text or "\u2013" in text):
                        found.append(f"{table}.{c} id={row.get('id', row.get('exercise_id'))}: {text[:70]!r}")
    return found


# The exercise sheet shows one bullet per cue. A list pasted in as one string
# ("['chest up', 'brace']") shows as a single bullet with brackets and quotes.
def nested_cues(source_dir=None):
    source_dir = Path(source_dir or SOURCE_DIR)
    return [f"{row['name']} ({row['id']}): {cue[:70]!r}"
            for row in json.loads((source_dir / "exercises.json").read_text())
            for cue in row.get("cues") or []
            if cue.lstrip().startswith("[")]


# A served session lists each movement once (FilterCompositionTests and
# ThinSportWeekShapeTests fail on a repeat), so a routine that names one
# exercise twice turns CI red the day the grid serves it. Recovery routines
# are exempt: rehab protocols pair variants of one drill (routine 35 runs the
# Alfredson heel drop straight knee, then bent knee). Decided 2026-12-02, 11e 4.13.
DUPLICATE_EXEMPT_PHASES = {"recovery"}


def repeated_exercises_in_routines(source_dir=None):
    source_dir = Path(source_dir or SOURCE_DIR)
    phase = {r["id"]: r.get("phase")
             for r in json.loads((source_dir / "routines.json").read_text())}
    seen, found = set(), []
    for row in json.loads((source_dir / "routine_exercises.json").read_text()):
        key = (row["routine_id"], row["exercise_id"])
        if phase.get(row["routine_id"]) in DUPLICATE_EXEMPT_PHASES:
            continue
        if key in seen:
            found.append(f"routine {key[0]} lists exercise {key[1]} twice (row id={row['id']})")
        seen.add(key)
    return found


# Deleting an exercise cascades to its routine rows and leaves a hole at that
# row's position. The 2026-05 prunes did that to 105 routines, unnoticed for
# six months (11e 4.25). Positions 1..n per routine make the next one show up
# here; renumber the routine, then check whether it still matches its description.
def routine_position_gaps(source_dir=None):
    source_dir = Path(source_dir or SOURCE_DIR)
    positions = {}
    for row in json.loads((source_dir / "routine_exercises.json").read_text()):
        positions.setdefault(row["routine_id"], []).append(row["position"])
    return [f"routine {rid} positions {sorted(ps)}"
            for rid, ps in sorted(positions.items())
            if sorted(ps) != list(range(1, len(ps) + 1))]


# A generated session picks only from slot_movements, so a wrong id there puts
# the wrong exercise in someone's workout. Foreign keys are off during the
# build, and the slug makes a mistyped id show up here.
SLOT_KINDS = ["squat", "hinge", "horizontal-push", "incline-push", "horizontal-pull",
              "vertical-push", "vertical-pull", "single-leg", "hamstring-isolation",
              "quad-isolation", "glute", "lateral-delt", "rear-delt", "biceps", "triceps",
              "calf", "core", "carry"]


def slot_movement_problems(source_dir=None):
    source_dir = Path(source_dir or SOURCE_DIR)
    exercises = {r["id"]: r for r in json.loads((source_dir / "exercises.json").read_text())}
    rows = json.loads((source_dir / "slot_movements.json").read_text())
    found, seen = [], set()
    for row in rows:
        label = f"{row['slug']} ({row['exercise_id']}) in {row['slot_kind']}"
        key = (row["exercise_id"], row["slot_kind"])
        if key in seen:
            found.append(f"{label}: listed twice")
        seen.add(key)
        if row["slot_kind"] not in SLOT_KINDS:
            found.append(f"{label}: unknown slot kind")
        exercise = exercises.get(row["exercise_id"])
        if exercise is None:
            found.append(f"{label}: no such exercise")
            continue
        if exercise["slug"] != row["slug"]:
            found.append(f"{label}: exercise {row['exercise_id']} is {exercise['slug']}")
        if exercise["modality"] != "strength":
            found.append(f"{label}: modality is {exercise['modality']}, slots take strength movements")
        if exercise["difficulty"] == "elite":
            found.append(f"{label}: elite movement")
    filled = {r["slot_kind"] for r in rows}
    found += [f"{kind}: no movements" for kind in SLOT_KINDS if kind not in filled]
    return found


def slot_fallback_problems(source_dir=None):
    source_dir = Path(source_dir or SOURCE_DIR)
    rows = json.loads((source_dir / "slot_fallbacks.json").read_text())
    found, by_kind = [], {}
    for row in rows:
        for kind in (row["slot_kind"], row["fallback_kind"]):
            if kind not in SLOT_KINDS:
                found.append(f"{kind}: unknown slot kind in a fallback")
        by_kind.setdefault(row["slot_kind"], []).append(row)
    for kind, group in by_kind.items():
        fallbacks = [r["fallback_kind"] for r in group]
        if kind in fallbacks:
            found.append(f"{kind}: falls back to itself")
        if len(set(fallbacks)) != len(fallbacks):
            found.append(f"{kind}: fallback listed twice")
        if sorted(r["position"] for r in group) != list(range(1, len(group) + 1)):
            found.append(f"{kind}: fallback positions are not 1..n")
    return found


TEMPLATE_OBJECTIVES = ["strength", "size", "general"]

# Movement tiers each template slot tier may be filled from. Keep in step with
# SlotTier.acceptedMovementTiers in PhaseTraining/Data/SessionTemplate.swift.
# A lead slot takes a main movement too: no kind has a beginner lead for every
# slot (vertical pull has none, single-leg and the isolation kinds no lead at all).
ACCEPTED_MOVEMENT_TIERS = {
    "lead": ["lead", "main"],
    "main": ["lead", "main"],
    "accessory": ["main", "accessory"],
}

# Order within a session: lead, then main, then accessory, with core and carry
# last whatever their tier.
TIER_RANK = {"lead": 0, "main": 1, "accessory": 2}
LAST_KINDS = {"core", "carry"}


def session_template_problems(source_dir=None):
    source_dir = Path(source_dir or SOURCE_DIR)
    templates = json.loads((source_dir / "session_templates.json").read_text())
    slots = json.loads((source_dir / "session_template_slots.json").read_text())
    movements = json.loads((source_dir / "slot_movements.json").read_text())
    beginner_tiers = {}
    for m in movements:
        if m["min_experience"] == "beginner":
            beginner_tiers.setdefault(m["slot_kind"], set()).add(m["tier"])

    found, ids = [], set()
    for t in templates:
        if t["id"] in ids:
            found.append(f"template {t['id']}: duplicate id")
        ids.add(t["id"])
        if t["objective"] not in TEMPLATE_OBJECTIVES:
            found.append(f"template {t['id']}: unknown objective {t['objective']}")

    by_template = {}
    for s in slots:
        label = f"template {s['template_id']} slot {s['position']}"
        if s["template_id"] not in ids:
            found.append(f"{label}: unknown template id")
        by_template.setdefault(s["template_id"], []).append(s)
        kind, tier, fallbacks = s["slot_kind"], s["tier"], s["fallback_kinds"]
        if kind not in SLOT_KINDS:
            found.append(f"{label}: unknown slot kind {kind}")
        if tier not in TIER_RANK:
            found.append(f"{label}: unknown tier {tier}")
        for f in fallbacks:
            if f not in SLOT_KINDS:
                found.append(f"{label}: unknown fallback kind {f}")
        if kind in fallbacks:
            found.append(f"{label}: {kind} falls back to itself")
        if len(set(fallbacks)) != len(fallbacks):
            found.append(f"{label}: fallback listed twice")
        if s["sets"] < 1:
            found.append(f"{label}: sets {s['sets']} out of range")
        if s["reps_min"] < 1 or s["reps_max"] < s["reps_min"]:
            found.append(f"{label}: reps {s['reps_min']}-{s['reps_max']} out of range")
        if s["rest_seconds"] < 0:
            found.append(f"{label}: rest {s['rest_seconds']} out of range")
        if not 5 <= s["rpe"] <= 10:
            found.append(f"{label}: rpe {s['rpe']} out of range (5 to 10)")
        if s["required"] not in (0, 1):
            found.append(f"{label}: required is {s['required']}, not 0 or 1")
        if kind in SLOT_KINDS and tier in ACCEPTED_MOVEMENT_TIERS \
                and not beginner_tiers.get(kind, set()) & set(ACCEPTED_MOVEMENT_TIERS[tier]):
            found.append(f"{label}: unfillable, no beginner {kind} movement at "
                         f"{' or '.join(ACCEPTED_MOVEMENT_TIERS[tier])}")

    for t in templates:
        group = sorted(by_template.get(t["id"], []), key=lambda s: s["position"])
        if not group:
            found.append(f"template {t['id']}: no slots")
            continue
        if not any(s["required"] == 1 for s in group):
            found.append(f"template {t['id']}: no required slot")
        if [s["position"] for s in group] != list(range(1, len(group) + 1)):
            found.append(f"template {t['id']}: positions {[s['position'] for s in group]} are not 1..n")
        ranked = [(3 if s["slot_kind"] in LAST_KINDS else TIER_RANK.get(s["tier"], 0), s["position"])
                  for s in group]
        for (rank_a, pos_a), (rank_b, pos_b) in zip(ranked, ranked[1:]):
            if rank_b < rank_a:
                found.append(f"template {t['id']}: out of order, slot {pos_b} ranks before slot {pos_a}")
    return found


def build(allow_renames=False):
    dashes = dashes_in_user_text()
    if dashes:
        sys.exit(f"Refusing to build: {len(dashes)} em or en dash(es) in user-visible text.\n"
                 + "\n".join(f"  {d}" for d in dashes[:10])
                 + "\nUse a comma, colon, period or parentheses.")
    nested = nested_cues()
    if nested:
        sys.exit(f"Refusing to build: {len(nested)} cue(s) hold a whole list in one string.\n"
                 + "\n".join(f"  {d}" for d in nested[:10])
                 + "\nStore each cue as its own string in exercises.json.")
    repeats = repeated_exercises_in_routines()
    if repeats:
        sys.exit(f"Refusing to build: {len(repeats)} repeated exercise(s) in a routine.\n"
                 + "\n".join(f"  {d}" for d in repeats[:10])
                 + "\nMerge the rows into one (put both prescriptions in reps or notes).")
    gaps = routine_position_gaps()
    if gaps:
        sys.exit(f"Refusing to build: {len(gaps)} routine(s) with positions other than 1..n.\n"
                 + "\n".join(f"  {d}" for d in gaps[:10])
                 + "\nA deleted exercise took its routine rows with it. Renumber the routine and"
                 + " check it still holds what its description names.")
    slots = slot_movement_problems()
    if slots:
        sys.exit(f"Refusing to build: {len(slots)} problem(s) in slot_movements.json.\n"
                 + "\n".join(f"  {d}" for d in slots[:10]))
    fallbacks = slot_fallback_problems()
    if fallbacks:
        sys.exit(f"Refusing to build: {len(fallbacks)} problem(s) in slot_fallbacks.json.\n"
                 + "\n".join(f"  {d}" for d in fallbacks[:10]))
    templates = session_template_problems()
    if templates:
        sys.exit(f"Refusing to build: {len(templates)} problem(s) in the session templates.\n"
                 + "\n".join(f"  {d}" for d in templates[:10]))
    if not SCHEMA_FILE.exists():
        sys.exit(f"schema not found: {SCHEMA_FILE}\nRun extract_to_source.py first.")

    # 0. Rename guard, against the coach.db the app currently ships.
    renamed = renamed_without_alias(APP_DB, SOURCE_DIR)
    if renamed and not allow_renames:
        lines = "\n".join(f"  {i}: {o!r} -> {n!r}" for i, o, n in renamed)
        sys.exit(
            f"Refusing to build: {len(renamed)} shipped exercise(s) renamed with no alias for the old name.\n"
            f"{lines}\n"
            "User history (previous sets, PRs, affinities) is keyed by name, so a rename splits it.\n"
            "Add each old name to db/source/exercise_aliases.json, or pass --allow-renames to accept the split."
        )

    if DEST_DB.exists():
        DEST_DB.unlink()

    # 1. Schema
    schema_sql = SCHEMA_FILE.read_text()
    conn = sqlite3.connect(DEST_DB)
    conn.executescript(schema_sql)

    # 2. Data — one table at a time, in dependency order
    print(f"Building {DEST_DB.relative_to(REPO_ROOT)}")
    for table in TABLES:
        path = SOURCE_DIR / f"{table}.json"
        if not path.exists():
            print(f"  skip {table:<35} (no source file)")
            continue
        with path.open() as f:
            rows = json.load(f)
        if not rows:
            print(f"  empty {table:<35} (0 rows)")
            continue
        cols = list(rows[0].keys())
        placeholders = ",".join("?" * len(cols))
        sql = f"INSERT INTO {table} ({','.join(cols)}) VALUES ({placeholders})"
        for row in rows:
            values = []
            for c in cols:
                v = row.get(c)
                if (table, c) in JSON_ARRAY_COLUMNS and v is not None:
                    v = json.dumps(v)
                values.append(v)
            conn.execute(sql, values)
        print(f"  loaded {table:<35} {len(rows):>5} rows")

    conn.commit()

    # 3. Verify
    cur = conn.execute(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
    )
    actual = [r[0] for r in cur.fetchall()]
    expected = sorted(TABLES)
    missing = [t for t in expected if t not in actual]
    extra = [t for t in actual if t not in expected]
    if missing:
        print(f"\nWARNING: tables in source but missing from DB: {missing}")
    if extra:
        print(f"\nWARNING: extra tables in DB not in source list: {extra}")

    conn.close()

    # 4. Copy to app resources
    APP_DB.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(DEST_DB, APP_DB)
    size = APP_DB.stat().st_size
    print(f"\nWrote {APP_DB.relative_to(REPO_ROOT)} ({size:,} bytes)")


if __name__ == "__main__":
    build(allow_renames="--allow-renames" in sys.argv[1:])
