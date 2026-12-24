#!/usr/bin/env python3
"""Save what a UI shard recorded about each case that failed at least once.

The shard retries a failing case, so a flake ends green and its result bundle
(up to 300 MB) is not uploaded. This keeps the useful part: for every case with
a failed try, the step-by-step activity log with timings and the attachments
(screenshots, screen recording, element tree).

Usage: python3 scripts/quality/flake_evidence.py BUNDLE OUT_DIR

Prints one ::warning:: line per case that failed and then passed. Exit 0 when
the bundle was read (OUT_DIR is only created when a case failed), 2 when not.
"""

import json
import os
import re
import subprocess
import sys


def tool(*args):
    out = subprocess.run(["xcrun", "xcresulttool", *args], check=True, capture_output=True, text=True)
    return out.stdout


def _failed_somewhere(node):
    return node.get("result") == "Failed" or any(_failed_somewhere(c) for c in node.get("children", []))


def failed_cases(node):
    """Yield (identifier, passed in the end) for each case with a failed try."""
    if node.get("nodeType") == "Test Case":
        if _failed_somewhere(node):
            yield node.get("nodeIdentifier", ""), node.get("result") == "Passed"
        return
    for child in node.get("children", []):
        yield from failed_cases(child)


def activity_lines(run):
    """Render one try as `seconds  indented step` lines."""
    steps = run.get("activities", [])
    start = next((s["startTime"] for s in steps if "startTime" in s), 0)
    lines = []

    def walk(step, depth):
        at = step.get("startTime")
        when = f"{at - start:7.1f}" if at else " " * 7
        lines.append(f"{when} {'  ' * depth}{step.get('title', '')}")
        for child in step.get("childActivities", []):
            walk(child, depth + 1)

    for step in steps:
        walk(step, 0)
    return lines


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    bundle, out = argv[1:]
    try:
        tests = json.loads(tool("get", "test-results", "tests", "--path", bundle))
    except (OSError, ValueError, subprocess.CalledProcessError) as e:
        print(f"flake_evidence: cannot read {bundle}: {e}", file=sys.stderr)
        return 2
    for ident, passed in [c for root in tests.get("testNodes", []) for c in failed_cases(root)]:
        folder = os.path.join(out, re.sub(r"\W+", "_", ident).strip("_"))
        os.makedirs(folder, exist_ok=True)
        if passed:
            print(f"::warning title=Flaky test::{ident} failed and then passed on a retry")
        try:
            log = json.loads(tool("get", "test-results", "activities", "--path", bundle, "--test-id", ident))
            with open(os.path.join(folder, "activities.txt"), "w") as f:
                for n, run in enumerate(log.get("testRuns", []), 1):
                    f.write(f"=== try {n}\n" + "\n".join(activity_lines(run)) + "\n")
            tool("export", "attachments", "--path", bundle, "--test-id", ident, "--output-path", folder)
        except (OSError, ValueError, subprocess.CalledProcessError) as e:
            print(f"flake_evidence: {ident}: {e}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
