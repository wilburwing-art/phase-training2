#!/usr/bin/env python3
"""Hold high-risk commits at the release until the owner approves them.

    release_gate.py            list what is waiting; exit 1 if anything is
    release_gate.py approve    the owner clears the list, typed at a terminal

release.yml runs the first form before it builds. docs/release/approvals.json
holds the baseline (the last release before this gate) and the approved commits.
An approval names one commit, so a later commit always needs its own.
Only the owner runs `approve`. It reads the answer from the terminal, which a
`claude -p` session does not have.
"""
from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

from risk_tier import git, tier_of_commit

FILE = Path(__file__).resolve().parents[2] / "docs/release/approvals.json"


def waiting(state: dict) -> list[tuple[str, list[str]]]:
    git("cat-file", "-e", state["baseline"] + "^{commit}")  # a shallow clone must fail here
    approved = set(state["approved"])
    out = []
    for sha in git("rev-list", "--reverse", "--first-parent", f"{state['baseline']}..HEAD").split():
        if sha in approved:
            continue
        tier, reasons = tier_of_commit(sha)
        if tier == "high":
            out.append((sha, reasons))
    return out


def main() -> int:
    state = json.loads(FILE.read_text())
    held = waiting(state)
    for sha, reasons in held:
        print(git("log", "-1", "--format=%h %ad %s", "--date=short", sha).strip())
        for r in reasons[:4]:
            print(f"    {r}")
        if len(reasons) > 4:
            print(f"    and {len(reasons) - 4} more files")
    if not held:
        print("RELEASE GATE clear")
        return 0
    print(f"RELEASE GATE {len(held)} high-risk commits wait for approval")
    if sys.argv[1:] != ["approve"]:
        print("Owner: python3 scripts/review/release_gate.py approve")
        return 1
    try:
        with open("/dev/tty", "r+b", buffering=0) as tty:
            tty.write(f"Type {len(held)} to approve these commits for release: ".encode())
            answer = tty.readline().decode().strip()
    except OSError:
        print("approve needs a terminal")
        return 1
    if answer != str(len(held)):
        print("Nothing approved.")
        return 1
    state["approved"] += [sha for sha, _ in held]
    FILE.write_text(json.dumps(state, indent=2) + "\n")
    print(f"Approved {len(held)}. Commit and push {FILE.name}, then tag the release.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as e:
        sys.exit(f"RELEASE GATE could not read the history: {e.stderr.strip()}")
