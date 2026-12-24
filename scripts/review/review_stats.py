#!/usr/bin/env python3
"""Review rounds, answered findings, reverts and held commits, from git.

    review_stats.py [--since 14.days]

Reads the `Review: rounds=1 fixed=2 declined=0` line /next writes into each
commit. Commits older than the review step are not counted.
"""
from __future__ import annotations

import argparse
import json
import re

from release_gate import FILE, waiting
from risk_tier import git, tier_of_commit

LINE = re.compile(r"^Review: rounds=(\d+) fixed=(\d+) declined=(\d+)", re.M)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--since", default="14.days")
    args = ap.parse_args()
    held = len(waiting(json.loads(FILE.read_text())))
    start = git("log", "--diff-filter=A", "--format=%H", "--", ".claude/agents/reviewer.md").split()
    if not start:
        print("BASELINE review: the review step is not committed yet")
        return
    rounds, fixed, declined, reverts = [], 0, 0, 0
    for entry in git("log", "--no-merges", f"--since={args.since}", "--format=%H%x1f%B%x1e", f"{start[-1]}..HEAD").split("\x1e"):
        if "\x1f" not in entry:
            continue
        sha, body = entry.strip().split("\x1f", 1)
        reverts += body.startswith("Revert ")
        m = LINE.search(body)
        if m:
            rounds.append(int(m[1]))
            fixed += int(m[2])
            declined += int(m[3])
        elif "Review: none" not in body and tier_of_commit(sha)[0] != "low":
            print(f"no Review line: {sha[:8]} {body.splitlines()[0][:90]}")
    mean = f"{sum(rounds) / len(rounds):.2f}" if rounds else "n/a"
    print(f"BASELINE review: reviewed={len(rounds)} mean_rounds={mean} fixed={fixed} declined={declined} reverts={reverts} held={held}")


if __name__ == "__main__":
    main()
