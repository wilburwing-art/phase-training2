#!/usr/bin/env python3
"""Risk tier of a change, read from the change itself.

    risk_tier.py PATH [PATH ...] uncommitted changes to those paths, new files included
    risk_tier.py --commit SHA    one commit

Prints `TIER high|normal|low` and one line per file that set it.
high    needs the security review and the owner's approval before a release
normal  the fresh-context review
low     docs only, no review
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys

# PlanStore is left out: generator items edit it often, a lost plan is
# generated again, and EraseAllDataTests covers its reset.
HIGH = [
    ("CI, build and signing", r"^\.github/|^Project\.yml$|\.entitlements$|(^|/)Info\.plist$|\.xcprivacy$|^scripts/(set-release-secrets|generate-coach-secrets)\.sh$|^scripts/asc/testflight_notify\.py$"),
    ("billing", r"\.storekit$|SubscriptionStore|Paywall|(Coach|UserModel)Entitlement\.swift$"),
    ("user data", r"^PhaseTraining/.*(UserDatabase[^/]*|Backup[^/]*|CloudBackup|MemoryStore|CoachConversationStore|SessionStore|SportLog|CustomRoutineStore|RecentPicksStore|ActivityDetectionStore|LegacyMotionStore|DiagnosticPayloadStore)\.swift$"),
    ("coach proxy", r"^proxy/"),
    ("the loop's own rules", r"^\.claude/(commands|agents|settings)|^REVIEW\.md$|^CLAUDE\.md$|^scripts/review/(?!cases\.json$)"),
]
TESTS = re.compile(r"^PhaseTraining(UI)?Tests/|^proxy/[^/]+/test/|^scripts/.*/test_[^/]+\.py$")
DOCS = re.compile(r"\.md$|^docs/")
VERSION_LINE = re.compile(r"^[+-]\s*(CURRENT_PROJECT_VERSION|MARKETING_VERSION):")


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def only_version_lines(diff: str) -> bool:
    """True when every changed line of a Project.yml diff is a version number."""
    changed = [l for l in diff.splitlines() if re.match(r"^[+-](?![+-]{2} )", l)]
    return bool(changed) and all(VERSION_LINE.match(l) for l in changed)


def classify(paths: list[str], project_diff: str = "") -> tuple[str, list[str]]:
    reasons = []
    for p in paths:
        if TESTS.search(p):
            continue
        if p == "Project.yml" and only_version_lines(project_diff):
            continue
        for name, pattern in HIGH:
            if re.search(pattern, p):
                reasons.append(f"{name}: {p}")
                break
    if reasons:
        return "high", reasons
    if paths and all(DOCS.search(p) for p in paths):
        return "low", []
    return "normal", []


def tier_of_commit(sha: str) -> tuple[str, list[str]]:
    paths = git("diff-tree", "--root", "--no-commit-id", "--name-only", "--no-renames", "-r", "-m", "--first-parent", sha).split("\n")
    diff = git("show", "--first-parent", "--format=", sha, "--", "Project.yml") if "Project.yml" in paths else ""
    return classify([p for p in paths if p], diff)


def tier_of_worktree(only: list[str]) -> tuple[str, list[str]]:
    paths = git("diff", "HEAD", "--name-only", "--no-renames", "--", *only).split("\n")
    paths += git("ls-files", "--others", "--exclude-standard", "--", *only).split("\n")
    if not any(paths):
        sys.exit("risk_tier: no uncommitted change in those paths")
    return classify([p for p in paths if p], git("diff", "HEAD", "--", "Project.yml"))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="*")
    ap.add_argument("--commit")
    args = ap.parse_args()
    if bool(args.paths) == bool(args.commit):
        ap.error("give the item's paths, or --commit")
    tier, reasons = tier_of_commit(args.commit) if args.commit else tier_of_worktree(args.paths)
    print(f"TIER {tier}")
    for r in reasons:
        print(f"  {r}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
