"""Tests for build_db.py's guards and the extract_to_source.py export. Run: python3 -m unittest scripts/db/test_build_db.py"""

import contextlib
import io
import json
import re
import shutil
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_db  # noqa: E402
import extract_to_source  # noqa: E402


class RenameGuardTests(unittest.TestCase):

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.shipped = self.tmp / "shipped.db"
        c = sqlite3.connect(self.shipped)
        c.execute("CREATE TABLE exercises (id INTEGER PRIMARY KEY, name TEXT)")
        c.executemany("INSERT INTO exercises VALUES (?, ?)", [(1, "Bench Press"), (2, "Pull-Up"), (3, "Plank")])
        c.commit()
        c.close()

    def write_source(self, exercises, aliases):
        (self.tmp / "exercises.json").write_text(json.dumps([{"id": i, "name": n} for i, n in exercises]))
        (self.tmp / "exercise_aliases.json").write_text(json.dumps(
            [{"id": k, "exercise_id": i, "alias": a} for k, (i, a) in enumerate(aliases)]))

    def test_unchanged_names_pass(self):
        self.write_source([(1, "Bench Press"), (2, "Pull-Up"), (3, "Plank")], [])
        self.assertEqual(build_db.renamed_without_alias(self.shipped, self.tmp), [])

    def test_rename_without_alias_is_reported(self):
        self.write_source([(1, "Barbell Bench Press"), (2, "Pull-Up"), (3, "Plank")], [])
        self.assertEqual(build_db.renamed_without_alias(self.shipped, self.tmp),
                         [(1, "Bench Press", "Barbell Bench Press")])

    def test_rename_with_old_name_as_alias_passes_case_insensitively(self):
        self.write_source([(1, "Barbell Bench Press"), (2, "Pull-Up"), (3, "Plank")], [(1, "bench press")])
        self.assertEqual(build_db.renamed_without_alias(self.shipped, self.tmp), [])

    def test_new_and_deleted_exercises_are_not_renames(self):
        self.write_source([(1, "Bench Press"), (2, "Pull-Up"), (4, "Nordic Curl")], [])
        self.assertEqual(build_db.renamed_without_alias(self.shipped, self.tmp), [])

    def test_no_shipped_db_means_nothing_to_guard(self):
        self.write_source([(1, "X")], [])
        self.assertEqual(build_db.renamed_without_alias(self.tmp / "absent.db", self.tmp), [])


class NestedCueTests(unittest.TestCase):

    def write_source(self, *cues):
        tmp = Path(tempfile.mkdtemp())
        (tmp / "exercises.json").write_text(json.dumps([{"id": 1, "name": "Row", "cues": list(cues)}]))
        return tmp

    def test_one_string_per_cue_passes(self):
        self.assertEqual(build_db.nested_cues(self.write_source("chest up", "brace")), [])

    def test_a_list_in_one_string_stops_the_build(self):
        source = self.write_source("['chest up', 'brace']")
        dest = source / "coach.db"
        with mock.patch.object(build_db, "SOURCE_DIR", source), \
             mock.patch.object(build_db, "DEST_DB", dest), \
             mock.patch.object(build_db, "APP_DB", source / "app.db"):
            with self.assertRaisesRegex(SystemExit, r"1 cue\(s\) hold a whole list.*\n  Row \(1\)"):
                build_db.build()
        self.assertFalse(dest.exists())

    def test_shipped_source_is_clean(self):
        self.assertEqual(build_db.nested_cues(), [])


class SlotMovementTests(unittest.TestCase):

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.exercises = [{"id": i + 1, "slug": f"move-{k}", "modality": "strength", "difficulty": "beginner"}
                          for i, k in enumerate(build_db.SLOT_KINDS)]
        self.rows = [{"exercise_id": i + 1, "slug": f"move-{k}", "slot_kind": k,
                      "tier": "main", "min_experience": "beginner"}
                     for i, k in enumerate(build_db.SLOT_KINDS)]

    def problems(self):
        (self.tmp / "exercises.json").write_text(json.dumps(self.exercises))
        (self.tmp / "slot_movements.json").write_text(json.dumps(self.rows))
        return build_db.slot_movement_problems(self.tmp)

    def test_valid_rows_pass(self):
        self.assertEqual(self.problems(), [])

    def test_slug_of_another_exercise_is_reported(self):
        self.rows[0]["exercise_id"] = 2
        self.assertEqual(len(self.problems()), 1)
        self.assertIn("exercise 2 is move-hinge", self.problems()[0])

    def test_missing_exercise_and_repeat_are_reported(self):
        self.rows.append(dict(self.rows[0]))
        self.rows[1]["exercise_id"] = 999
        found = "\n".join(self.problems())
        self.assertIn("listed twice", found)
        self.assertIn("no such exercise", found)

    def test_drills_and_elite_movements_are_reported(self):
        self.exercises[0]["modality"] = "sport_drill"
        self.exercises[1]["difficulty"] = "elite"
        found = "\n".join(self.problems())
        self.assertIn("modality is sport_drill", found)
        self.assertIn("elite movement", found)

    def test_unknown_and_empty_kinds_are_reported(self):
        self.rows[0]["slot_kind"] = "squats"
        found = "\n".join(self.problems())
        self.assertIn("unknown slot kind", found)
        self.assertIn("squat: no movements", found)

    def test_shipped_source_is_clean_and_in_the_database(self):
        self.assertEqual(build_db.slot_movement_problems(), [])
        rows = json.loads((build_db.SOURCE_DIR / "slot_movements.json").read_text())
        conn = sqlite3.connect(build_db.APP_DB)
        stored = conn.execute("SELECT exercise_id, slug, slot_kind, tier, min_experience FROM slot_movements").fetchall()
        conn.close()
        self.assertEqual(set(stored), {tuple(r[c] for c in ("exercise_id", "slug", "slot_kind", "tier", "min_experience"))
                                       for r in rows})


class SlotFallbackTests(unittest.TestCase):

    def problems(self, *rows):
        tmp = Path(tempfile.mkdtemp())
        keys = ("slot_kind", "position", "fallback_kind")
        (tmp / "slot_fallbacks.json").write_text(json.dumps([dict(zip(keys, r)) for r in rows]))
        return "\n".join(build_db.slot_fallback_problems(tmp))

    def test_valid_rows_pass(self):
        self.assertEqual(self.problems(("biceps", 1, "vertical-pull"), ("biceps", 2, "horizontal-pull")), "")

    def test_bad_rows_are_reported(self):
        self.assertIn("arms: unknown slot kind", self.problems(("biceps", 1, "arms")))
        self.assertIn("falls back to itself", self.problems(("biceps", 1, "biceps")))
        self.assertIn("listed twice", self.problems(("biceps", 1, "hinge"), ("biceps", 2, "hinge")))
        self.assertIn("not 1..n", self.problems(("biceps", 2, "hinge")))

    def test_shipped_source_is_clean_and_in_the_database(self):
        self.assertEqual(build_db.slot_fallback_problems(), [])
        rows = json.loads((build_db.SOURCE_DIR / "slot_fallbacks.json").read_text())
        conn = sqlite3.connect(build_db.APP_DB)
        stored = conn.execute("SELECT slot_kind, position, fallback_kind FROM slot_fallbacks").fetchall()
        conn.close()
        self.assertEqual(sorted(stored), sorted((r["slot_kind"], r["position"], r["fallback_kind"]) for r in rows))


class SessionTemplateTests(unittest.TestCase):

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.templates = [{"id": "t", "name": "T", "objective": "general"}]
        self.slots = [
            self.slot(1, "squat", "lead", required=1, fallbacks=["single-leg"]),
            self.slot(2, "horizontal-push", "main"),
            self.slot(3, "biceps", "accessory"),
            self.slot(4, "core", "main"),
        ]
        self.movements = [
            {"exercise_id": 1, "slug": "a", "slot_kind": "squat", "tier": "lead", "min_experience": "beginner"},
            {"exercise_id": 2, "slug": "b", "slot_kind": "horizontal-push", "tier": "main", "min_experience": "beginner"},
            {"exercise_id": 3, "slug": "c", "slot_kind": "biceps", "tier": "accessory", "min_experience": "beginner"},
            {"exercise_id": 4, "slug": "d", "slot_kind": "core", "tier": "main", "min_experience": "beginner"},
        ]

    @staticmethod
    def slot(position, kind, tier, required=0, fallbacks=None):
        return {"template_id": "t", "position": position, "slot_kind": kind, "tier": tier,
                "sets": 3, "reps_min": 8, "reps_max": 10, "rest_seconds": 90, "rpe": 7.5,
                "required": required, "fallback_kinds": fallbacks or []}

    def problems(self):
        (self.tmp / "session_templates.json").write_text(json.dumps(self.templates))
        (self.tmp / "session_template_slots.json").write_text(json.dumps(self.slots))
        (self.tmp / "slot_movements.json").write_text(json.dumps(self.movements))
        return "\n".join(build_db.session_template_problems(self.tmp))

    def test_valid_fixture_passes(self):
        self.assertEqual(self.problems(), "")

    def test_template_problems_are_reported(self):
        self.templates.append({"id": "t", "name": "Again", "objective": "power"})
        self.templates.append({"id": "empty", "name": "E", "objective": "size"})
        found = self.problems()
        self.assertIn("template t: duplicate id", found)
        self.assertIn("unknown objective power", found)
        self.assertIn("template empty: no slots", found)

    def test_unknown_kind_tier_and_template_are_reported(self):
        self.slots[1]["slot_kind"] = "push"
        self.slots[2]["tier"] = "finisher"
        self.slots.append(dict(self.slot(1, "squat", "lead"), template_id="ghost"))
        found = self.problems()
        self.assertIn("slot 2: unknown slot kind push", found)
        self.assertIn("slot 3: unknown tier finisher", found)
        self.assertIn("template ghost slot 1: unknown template id", found)

    def test_no_required_slot_is_reported(self):
        self.slots[0]["required"] = 0
        self.assertIn("template t: no required slot", self.problems())

    def test_position_gap_is_reported(self):
        self.slots[3]["position"] = 5
        self.assertIn("positions [1, 2, 3, 5] are not 1..n", self.problems())

    def test_out_of_order_names_template_and_both_positions(self):
        self.slots[1]["tier"] = "accessory"
        self.slots[2]["tier"] = "main"
        self.movements[2]["tier"] = "main"
        found = self.problems()
        self.assertIn("template t: out of order, slot 3 ranks before slot 2", found)
        self.assertEqual(found.count("out of order"), 1)

    def test_core_and_carry_rank_last_whatever_their_tier(self):
        self.slots[2], self.slots[3] = dict(self.slots[3], position=3), dict(self.slots[2], position=4)
        self.assertIn("out of order, slot 4 ranks before slot 3", self.problems())

    def test_lead_slot_with_only_accessory_movements_is_unfillable(self):
        self.movements[0]["tier"] = "accessory"
        self.assertIn("slot 1: unfillable, no beginner squat movement at lead or main", self.problems())

    def test_lead_slot_passes_with_only_a_main_movement(self):
        self.movements[0]["tier"] = "main"
        self.assertEqual(self.problems(), "")

    def test_movement_above_beginner_does_not_fill(self):
        self.movements[1]["min_experience"] = "intermediate"
        self.assertIn("slot 2: unfillable", self.problems())

    def test_accessory_slot_does_not_take_a_lead(self):
        self.movements[2]["tier"] = "lead"
        self.assertIn("slot 3: unfillable", self.problems())

    def test_fallback_problems_are_reported(self):
        self.slots[0]["fallback_kinds"] = ["squat", "hinge", "hinge", "legs"]
        found = self.problems()
        self.assertIn("squat falls back to itself", found)
        self.assertIn("fallback listed twice", found)
        self.assertIn("unknown fallback kind legs", found)

    def test_prescription_out_of_range_is_reported(self):
        self.slots[0].update(sets=0, rest_seconds=-1, rpe=10.5)
        self.slots[1].update(reps_min=10, reps_max=8)
        self.slots[2].update(rpe=4.5)
        found = self.problems()
        for text in ("sets 0", "rest -1", "rpe 10.5", "reps 10-8", "rpe 4.5"):
            self.assertIn(text, found)

    def test_shipped_source_is_clean_and_in_the_database(self):
        self.assertEqual(build_db.session_template_problems(), [])
        source = build_db.SOURCE_DIR
        templates = json.loads((source / "session_templates.json").read_text())
        slots = json.loads((source / "session_template_slots.json").read_text())
        self.assertGreater(len(templates), 0)
        conn = sqlite3.connect(build_db.APP_DB)
        stored_templates = conn.execute("SELECT id, name, objective FROM session_templates").fetchall()
        stored_slots = conn.execute(
            "SELECT template_id, position, slot_kind, tier, sets, reps_min, reps_max, rest_seconds,"
            " rpe, required, fallback_kinds FROM session_template_slots").fetchall()
        conn.close()
        self.assertEqual(sorted(stored_templates), sorted((t["id"], t["name"], t["objective"]) for t in templates))
        cols = ("template_id", "position", "slot_kind", "tier", "sets", "reps_min", "reps_max",
                "rest_seconds", "rpe", "required")
        self.assertEqual(sorted(r[:10] + (json.loads(r[10]),) for r in stored_slots),
                         sorted(tuple(s[c] for c in cols) + (s["fallback_kinds"],) for s in slots))


class SourceExportTests(unittest.TestCase):

    def export(self, root, db=None):
        source = root / "source"
        with mock.patch.multiple(extract_to_source, REPO_ROOT=root, SOURCE_DIR=source,
                                 SCHEMA_FILE=source / "_schema.sql",
                                 DB_PATH=db or extract_to_source.DB_PATH), \
                contextlib.redirect_stdout(io.StringIO()):
            extract_to_source.extract()
        return source

    def copy_of_source(self, root):
        shutil.copytree(build_db.SOURCE_DIR, root / "source", ignore=shutil.ignore_patterns("media"))
        return {p.name: p.read_bytes() for p in (root / "source").iterdir() if p.is_file()}

    def changed(self, root, before):
        return sorted(n for n, b in before.items() if (root / "source" / n).read_bytes() != b)

    def test_export_of_the_shipped_db_changes_no_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            before = self.copy_of_source(root)
            self.export(root)
            self.assertEqual(self.changed(root, before), [])

    def test_one_edited_row_changes_only_that_row(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            before = self.copy_of_source(root)
            db = root / "coach.db"
            shutil.copy(build_db.APP_DB, db)
            conn = sqlite3.connect(db)
            conn.execute("UPDATE slot_movements SET tier = 'main' "
                         "WHERE exercise_id = 57 AND slot_kind = 'squat'")
            conn.commit()
            conn.close()
            self.export(root, db)
            self.assertEqual(self.changed(root, before), ["slot_movements.json"])
            old = before["slot_movements.json"].decode().splitlines()
            new = (root / "source" / "slot_movements.json").read_text().splitlines()
            self.assertEqual(len(old), len(new))
            diff = [(a, b) for a, b in zip(old, new) if a != b]
            self.assertEqual(len(diff), 1)
            self.assertEqual(diff[0][0].replace('"tier": "lead"', '"tier": "main"'), diff[0][1])

    def test_both_scripts_share_one_table_list(self):
        self.assertIs(extract_to_source.TABLES, build_db.TABLES)
        self.assertIs(extract_to_source.JSON_ARRAY_COLUMNS, build_db.JSON_ARRAY_COLUMNS)

    def test_table_missing_from_the_db_stops_before_writing(self):
        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.object(extract_to_source, "TABLES", build_db.TABLES + ["new_table"]):
            with self.assertRaisesRegex(SystemExit, "new_table"):
                self.export(Path(tmp))
            self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_export_keeps_every_table_and_row(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = self.export(Path(tmp))
            conn = sqlite3.connect(":memory:")
            conn.executescript((source / "_schema.sql").read_text())
            created = {r[0] for r in conn.execute(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")}
            conn.close()
            self.assertEqual(created, set(build_db.TABLES))

            def rows(folder, table):
                return sorted(json.dumps(r, sort_keys=True)
                              for r in json.loads((folder / f"{table}.json").read_text()))
            for table in build_db.TABLES:
                self.assertEqual(rows(source, table), rows(build_db.SOURCE_DIR, table), table)


class BarTextTests(unittest.TestCase):
    """Workout generator 1.21: an exercise with no bar in its equipment never
    tells the user to grip or hold the bar. Cable and pulldown attachments are
    bars too, so those rows are exempt."""

    HELD = [
        re.compile(r"\b(grip|grips|gripping|hold|holds|holding)\s+the\s+bar\b", re.I),
        re.compile(r"\bbar on (the )?back\b", re.I),
        re.compile(r"\bbar (stays )?close\b", re.I),
    ]
    THE_BAR = re.compile(r"(\w+)?\s*\bthe bar\b", re.I)
    PLACE_WORDS = {"over", "from", "under", "toward", "towards", "to", "above", "below", "past", "clears"}
    EXEMPT = {"cable-machine", "cable-crossover", "lat-pulldown"}

    def held_bar_phrases(self, text):
        found = [m.group(0) for p in self.HELD for m in p.finditer(text)]
        found += [m.group(0).strip() for m in self.THE_BAR.finditer(text)
                  if (m.group(1) or "").lower() not in self.PLACE_WORDS]
        return found

    def bar_equipment(self, equipment):
        return {e["id"] for e in equipment
                if "bar" in e["name"].lower() or e["slug"] in {"smith-machine", "landmine"}}

    def test_phrases_the_check_catches(self):
        self.assertTrue(self.held_bar_phrases("Grip the bar shoulder-width."))
        self.assertTrue(self.held_bar_phrases("Bar on back. Step back."))
        self.assertTrue(self.held_bar_phrases("keeping the bar close to the legs"))
        self.assertTrue(self.held_bar_phrases("Set the bar in a front rack."))
        self.assertFalse(self.held_bar_phrases("Loop a band over the bar for assist."))
        self.assertFalse(self.held_bar_phrases("Hold dumbbells at the sides."))

    def test_no_bar_text_without_a_bar(self):
        source = build_db.SOURCE_DIR
        exercises = json.loads((source / "exercises.json").read_text())
        equipment = json.loads((source / "equipment.json").read_text())
        links = json.loads((source / "exercise_equipment.json").read_text())
        slug = {e["id"]: e["slug"] for e in equipment}
        bars = self.bar_equipment(equipment)
        held = {}
        for link in links:
            held.setdefault(link["exercise_id"], set()).add(link["equipment_id"])
        self.assertGreater(len(exercises), 600)
        problems = []
        for row in exercises:
            ids = held.get(row["id"], set())
            if ids & bars or {slug[i] for i in ids} & self.EXEMPT:
                continue
            text = " | ".join([row.get("description") or "", row.get("instructions") or "",
                               *(row.get("cues") or [])])
            phrases = self.held_bar_phrases(text)
            if phrases:
                problems.append(f"{row['name']} ({row['id']}): {phrases}")
        self.assertEqual(problems, [])


class StepTextTests(unittest.TestCase):
    """Workout generator 1.24: a regression or progression names a different
    movement, and the glute bridge's text stays in the bridge family."""

    @staticmethod
    def fold(text):
        return re.sub(r"[\s\-]+", " ", (text or "").lower()).strip(" .")

    def exercises(self):
        rows = json.loads((build_db.SOURCE_DIR / "exercises.json").read_text())
        self.assertGreater(len(rows), 600)
        return rows

    def test_no_step_names_its_own_exercise(self):
        problems = [f"{row['name']} ({row['id']}) {field}: {row[field]}"
                    for row in self.exercises()
                    for field in ("regression", "progression")
                    if self.fold(row.get(field)) == self.fold(row["name"])]
        self.assertEqual(problems, [])

    def test_glute_bridge_names_no_rdl(self):
        bridge = next(row for row in self.exercises() if row["id"] == 1020)
        for field in ("progression", "home_variation"):
            self.assertNotRegex(bridge[field] or "", r"\bRDL\b|deadlift", field)

    def test_bridge_and_kickback_rows_name_no_rdl(self):
        """Workout generator 1.27: 1080 and 1021 kept the hinge template."""
        problems = [f"{row['name']} ({row['id']}) {field}: {row[field]}"
                    for row in self.exercises()
                    if re.search(r"Bridge|Kickback", row["name"])
                    for field in ("progression", "home_variation")
                    if re.search(r"\bRDL\b|deadlift", row.get(field) or "", re.I)]
        self.assertEqual(problems, [])

    def test_flat_rows_name_no_pull_up_bar(self):
        """Workout generator 1.27: 1018 and 1019 are done lying on the floor
        and kept the hanging rows' text."""
        text_fields = ("regression", "progression", "home_variation",
                       "common_compensations", "time_efficient_variation")
        problems = [f"{row['name']} ({row['id']}) {field}: {row[field]}"
                    for row in self.exercises()
                    if row["name"].startswith("Flat")
                    for field in text_fields
                    if re.search(r"pull[\s\-]?up bar|swinging|kipping|grip",
                                 str(row.get(field) or ""), re.I)]
        self.assertEqual(problems, [])


if __name__ == "__main__":
    unittest.main()
