#!/usr/bin/env python3
"""Unit tests for flake_report.py and flake_evidence.py.

Run directly:  python3 scripts/quality/test_flake_scripts.py

LOG holds lines from the large-text shard of nightly 51115789101, where one
case passed on its retry and another failed all three tries.
"""

import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import flake_evidence  # noqa: E402
import flake_report  # noqa: E402

STAMP = "2026-12-22T17:32:45.1234567Z "
LOG = "\n".join(STAMP + line for line in [
    "Failing tests:",
    "\tCustomExerciseUITests.testCreate()",
    "\tProgressLargeTextUITests.test_checkIns()",
    "",
    "** TEST EXECUTE FAILED **",
    "Test Suite 'Selected tests' started at 2026-12-22 17:07:41.342.",
    "Test Suite 'CustomExerciseUITests' started at 2026-12-22 17:07:41.343.",
    "##[error]    testCreate, XCTAssertTrue failed - partial query should still offer Create",
    "    \x1b[32m✔\x1b[0m testCreate (125.730 seconds)",
    "Test Suite 'ProgressLargeTextUITests' started at 2026-12-22 17:13:42.652.",
    "    ✔ test_cards (93.691 seconds)",
    '##[error]    test_checkIns, XCTAssertLessThan failed: ("56.0") is not less than ("15.0")',
    '##[error]    test_checkIns, XCTAssertLessThan failed: ("56.0") is not less than ("15.0")',
    "##[error]Process completed with exit code 65.",
])


def run(n, sha, conclusion="success"):
    return {"databaseId": n, "headSha": sha, "conclusion": conclusion,
            "createdAt": f"2026-12-{n:02d}T00:00:00Z", "event": "push"}


def job(passed=0, errors=(), red=False):
    return {"core": {"S.t": {"passed": passed, "errors": list(errors), "red": red, "seconds": 1.0}}}


class ReportTests(unittest.TestCase):

    def test_log_parses_passes_errors_and_final_failures(self):
        cases = flake_report.parse_job(LOG)
        self.assertEqual(cases["CustomExerciseUITests.testCreate"]["passed"], 1)
        self.assertEqual(cases["CustomExerciseUITests.testCreate"]["seconds"], 125.73)
        self.assertEqual(cases["ProgressLargeTextUITests.test_cards"]["errors"], [])
        self.assertEqual(len(cases["ProgressLargeTextUITests.test_checkIns"]["errors"]), 2)
        self.assertTrue(cases["ProgressLargeTextUITests.test_checkIns"]["red"])

    def test_a_pass_after_a_failure_is_a_flake_even_in_a_red_shard(self):
        out = flake_report.classify(flake_report.outcomes(
            [(run(22, "a", "failure"), 1, {"ui": flake_report.parse_job(LOG)})]))
        self.assertEqual(len(out["CustomExerciseUITests.testCreate"]["absorbed"]), 1)
        self.assertEqual(len(out["ProgressLargeTextUITests.test_checkIns"]["red"]), 1)
        self.assertNotIn("ProgressLargeTextUITests.test_cards", out)

    def test_same_commit_red_and_green_is_a_flake_and_other_commits_are_not(self):
        red = job(errors=["boom"], red=True)
        same = flake_report.classify(flake_report.outcomes([(run(1, "a"), 1, red), (run(2, "a"), 1, job(1))]))
        self.assertEqual(len(same["S.t"]["split"]), 1)
        other = flake_report.classify(flake_report.outcomes([(run(1, "a"), 1, red), (run(2, "b"), 1, job(1))]))
        self.assertEqual((len(other["S.t"]["split"]), len(other["S.t"]["red"])), (0, 1))

    def test_report_says_when_logs_are_missing(self):
        self.assertIn("2 run logs could not be read", flake_report.markdown({}, 7, 5, 2))


class EvidenceTests(unittest.TestCase):

    def test_crash_fixture_names_its_failed_case(self):
        with open(os.path.join(HERE, "fixtures", "xcresult-tests-crash.json")) as f:
            tests = json.load(f)
        found = [c for root in tests["testNodes"] for c in flake_evidence.failed_cases(root)]
        self.assertTrue(found)
        self.assertTrue(all(ident and not passed for ident, passed in found))

    def test_a_retried_case_counts_and_a_clean_one_does_not(self):
        def case(name, *results):
            return {"nodeType": "Test Case", "nodeIdentifier": name, "result": results[-1],
                    "children": [{"nodeType": "Repetition", "result": r} for r in results]}
        root = {"nodeType": "Test Suite", "result": "Passed",
                "children": [case("S/a()", "Failed", "Passed"), case("S/b()", "Passed")]}
        self.assertEqual(list(flake_evidence.failed_cases(root)), [("S/a()", True)])

    def test_activity_lines_are_seconds_from_the_start(self):
        lines = flake_evidence.activity_lines({"activities": [
            {"title": "Start", "startTime": 100.0},
            {"title": "Tap", "startTime": 103.5, "childActivities": [{"title": "Find"}]}]})
        self.assertEqual(lines, ["    0.0 Start", "    3.5 Tap", "          Find"])


if __name__ == "__main__":
    unittest.main()
