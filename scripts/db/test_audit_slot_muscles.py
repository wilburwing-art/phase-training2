"""Tests for audit_slot_muscles.py. Run: python3 -m unittest scripts/db/test_audit_slot_muscles.py"""

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_slot_muscles as audit  # noqa: E402
import build_db  # noqa: E402

MUSCLES = ["quadriceps", "glutes", "hamstrings", "biceps"]


class SlotMuscleAuditTests(unittest.TestCase):

    def flags(self, primaries, kind="squat"):
        tmp = Path(tempfile.mkdtemp())
        (tmp / "muscle_groups.json").write_text(
            json.dumps([{"id": i, "slug": s} for i, s in enumerate(MUSCLES)]))
        (tmp / "exercise_muscles.json").write_text(
            json.dumps([{"exercise_id": 1, "muscle_group_id": i,
                         "role": "primary" if s in primaries else "secondary"}
                        for i, s in enumerate(MUSCLES)]))
        (tmp / "slot_movements.json").write_text(
            json.dumps([{"exercise_id": 1, "slug": "move", "slot_kind": kind}]))
        return audit.flags(tmp)

    def test_matching_primaries_pass(self):
        self.assertEqual(self.flags(["quadriceps", "glutes"]), {})

    def test_no_primary_is_flagged(self):
        self.assertEqual(self.flags([]), {("move", "squat"): ["no primary"]})

    def test_three_primaries_are_flagged(self):
        self.assertIn("3 primaries", self.flags(["quadriceps", "glutes", "hamstrings"])[("move", "squat")][0])

    def test_missing_target_is_flagged(self):
        self.assertIn("no primary a squat slot is for", self.flags(["glutes"])[("move", "squat")][0])

    def test_primary_outside_the_kind_is_flagged(self):
        self.assertEqual(self.flags(["quadriceps", "biceps"]),
                         {("move", "squat"): ["primary outside a squat slot: biceps"]})

    def secondary(self, kind, **roles):
        tmp = Path(tempfile.mkdtemp())
        slugs = sorted(roles)
        (tmp / "muscle_groups.json").write_text(
            json.dumps([{"id": i, "slug": s} for i, s in enumerate(slugs)]))
        (tmp / "exercise_muscles.json").write_text(
            json.dumps([{"exercise_id": 1, "muscle_group_id": i, "role": roles[s]}
                        for i, s in enumerate(slugs)]))
        (tmp / "slot_movements.json").write_text(
            json.dumps([{"exercise_id": 1, "slug": "move", "slot_kind": kind}]))
        return audit.secondary_flags(tmp)

    def test_helper_passes_as_primary_or_secondary(self):
        self.assertEqual(self.secondary("horizontal-pull", lats="primary", biceps="secondary"), {})
        self.assertEqual(self.secondary("vertical-pull", lats="primary", biceps="primary"), {})

    def test_missing_helper_is_flagged(self):
        self.assertIn("no primary or secondary among biceps",
                      self.secondary("horizontal-pull", lats="primary")[("move", "horizontal-pull")][0])

    def test_stabilizer_helper_is_flagged(self):
        self.assertIn(("move", "horizontal-pull"),
                      self.secondary("horizontal-pull", lats="primary", biceps="stabilizer"))

    def test_bracing_muscle_is_flagged_as_secondary_only(self):
        tags = dict(quadriceps="primary", glutes="secondary")
        self.assertEqual(self.secondary("squat", core="secondary", **tags),
                         {("move", "squat"): ["secondary outside a squat slot: core"]})
        self.assertEqual(self.secondary("squat", core="stabilizer", **tags), {})

    def test_exception_clears_a_flag_and_a_stale_one_fails(self):
        key = ("move", "squat")
        self.assertEqual(audit.report({key: ["no primary"]}, {key: "why"}), [])
        self.assertEqual(len(audit.report({}, {key: "why"})), 1)

    def test_every_kind_has_rules(self):
        self.assertEqual(set(audit.KIND_MUSCLES), set(build_db.SLOT_KINDS))
        self.assertEqual(set(audit.KIND_HELPERS), set(build_db.SLOT_KINDS))

    def test_shipped_source_is_clean(self):
        self.assertEqual(audit.report(audit.flags(), audit.EXCEPTIONS), [])
        self.assertEqual(audit.report(audit.secondary_flags(), audit.SECONDARY_EXCEPTIONS), [])


if __name__ == "__main__":
    unittest.main()
