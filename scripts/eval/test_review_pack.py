#!/usr/bin/env python3
"""Run: python3 scripts/eval/test_review_pack.py"""
import contextlib
import io
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import review_pack as rp


def sessions(pairs=10):
    return [{"pair": n, "source": source, "origin": f"SECRET {source} {n}", "goal": "Size", "level": "Beginner",
             "equipment": "Full gym", "minutes": 45,
             "exercises": [{"name": f"Lift {n}", "sets": 3, "reps": "8-12", "rest": 90}]}
            for n in range(1, pairs + 1) for source in rp.SOURCES]


def filled(pack, key, points, marks=()):
    """The pack with `points[source]` on every page and yes on `marks`."""
    parts = re.split(r"(?m)^(?=## Session )", pack)
    for i, part in enumerate(parts[1:], 1):
        parts[i] = (part.replace(rp.SCORE_LINE, f"{rp.SCORE_LINE} {points[key['pages'][str(i)]['source']]}")
                    .replace(rp.MARK_LINE, f"{rp.MARK_LINE} {'yes' if str(i) in marks else 'no'}"))
    return "".join(parts)


def page_of(key, source):
    return next(n for n, p in key["pages"].items() if p["source"] == source)


class Shuffling(unittest.TestCase):
    def test_every_session_is_on_one_page_and_pairs_are_apart(self):
        for seed in range(50):
            order = rp.shuffled(sessions(), seed)
            self.assertCountEqual([s["origin"] for s in order], [s["origin"] for s in sessions()])
            self.assertTrue(all(a["pair"] != b["pair"] for a, b in zip(order, order[1:])))

    def test_the_seed_decides_the_order(self):
        self.assertEqual(rp.shuffled(sessions(), 1), rp.shuffled(sessions(), 1))
        self.assertNotEqual(rp.shuffled(sessions(), 1), rp.shuffled(sessions(), 2))

    def test_the_key_names_the_session_on_each_page(self):
        pack, key = rp.build(sessions(), 3)
        pages = re.split(r"^## Session \d+$", pack, flags=re.M)[1:]
        for n, body in enumerate(pages, 1):
            self.assertIn(f"| Lift {key['pages'][str(n)]['pair']} |", body)


class Blinding(unittest.TestCase):
    def test_no_title_or_source_reaches_the_pack(self):
        pack, _ = rp.build(sessions(), 3)
        self.assertNotIn("SECRET", pack)
        self.assertNotIn("generated", pack)

    def test_a_field_only_one_source_has_is_left_out(self):
        extra = sessions()
        for s in extra:
            s["exercises"][0].update(rpe="RPE LEAK", notes="NOTE LEAK")
        self.assertNotIn("LEAK", rp.build(extra, 3)[0])

    def test_both_sources_write_reps_and_rest_the_same_way(self):
        for raw, shown in [("8\u201312", "8-12"), ("30-45s", "30-45 sec"), ("20-40 sec per side", "20-40 sec per side"),
                           ("10/side", "10 per side"), ("10 each leg", "10 per side"), ("40m", "40 m"),
                           ("30-50 ft", "30-50 ft"), ("5", "5")]:
            self.assertEqual(rp.reps_text(raw), shown)
        self.assertEqual([rp.rest_text(s) for s in (45, 90, 120)], ["45 sec", "1 min 30 sec", "2 min"])

    def test_an_uneven_pack_is_refused(self):
        with self.assertRaises(rp.PackError):
            rp.build(sessions()[:-1], 3)
        with self.assertRaises(rp.PackError):
            rp.build([], 3)


class Scoring(unittest.TestCase):
    def setUp(self):
        self.pack, self.key = rp.build(sessions(), 3)

    def test_equal_means_and_no_marks_pass(self):
        lines, passed = rp.score(filled(self.pack, self.key, {"written": 4, "generated": 4}), self.key)
        self.assertTrue(passed)
        self.assertEqual(lines, ["written: mean 4.00, 0 marked", "generated: mean 4.00, 0 marked", "PASS"])

    def test_a_lower_generated_mean_fails(self):
        self.assertFalse(rp.score(filled(self.pack, self.key, {"written": 4, "generated": 3}), self.key)[1])

    def test_one_marked_generated_session_fails_and_is_named(self):
        n = page_of(self.key, "generated")
        lines, passed = rp.score(filled(self.pack, self.key, {"written": 3, "generated": 5}, {n}), self.key)
        self.assertFalse(passed)
        self.assertIn(f"marked: session {n}, generated, {self.key['pages'][n]['origin']}", lines)

    def test_a_marked_written_session_is_named_and_does_not_fail(self):
        n = page_of(self.key, "written")
        lines, passed = rp.score(filled(self.pack, self.key, {"written": 3, "generated": 3}, {n}), self.key)
        self.assertTrue(passed)
        self.assertTrue(any(line.startswith(f"marked: session {n}, written") for line in lines))

    def test_blank_or_odd_answers_are_listed(self):
        with self.assertRaises(rp.PackError) as blank:
            rp.score(self.pack, self.key)
        self.assertEqual(len(str(blank.exception).splitlines()), 40)
        with self.assertRaises(rp.PackError):
            rp.score(filled(self.pack, self.key, {"written": 4, "generated": 6}), self.key)


class CommandLine(unittest.TestCase):
    def test_a_pack_with_answers_is_not_overwritten(self):
        with tempfile.TemporaryDirectory() as tmp, contextlib.redirect_stdout(io.StringIO()), \
                contextlib.redirect_stderr(io.StringIO()):
            source = Path(tmp) / "sessions.json"
            source.write_text(json.dumps(sessions()))
            build = ["--build", str(source), "--dir", tmp]
            self.assertEqual(rp.main(build), 0)
            self.assertEqual(rp.main(build), 0)
            self.assertEqual(rp.main(["--score", "--dir", tmp]), 2)
            pack, key = Path(tmp) / "pack.md", json.loads((Path(tmp) / "key.json").read_text())
            pack.write_text(filled(pack.read_text(), key, {"written": 4, "generated": 4}))
            self.assertEqual(rp.main(build), 2)
            self.assertEqual(rp.main(["--score", "--dir", tmp]), 0)


if __name__ == "__main__":
    unittest.main()
