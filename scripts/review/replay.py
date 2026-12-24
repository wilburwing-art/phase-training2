#!/usr/bin/env python3
"""Replay past commits through the reviewer agent and score what it catches.

    replay.py                     every case, 4 at a time
    replay.py --case rebuild-clock --model sonnet
    replay.py --out DIR           keep each report there

Each case runs in a throwaway clone whose history stops at that commit, so the
later fix is out of reach. The clone gets today's reviewer.md and REVIEW.md.
Run it after any edit to either file or a change of model, and keep the edit
only if the score holds.

A bug or stale_test case is caught when one finding names a listed file and
matches every listed term. That is a text match: read the report before you
trust a close call. A quiet case has no known bug, so an important finding
there is a likely false alarm, or a bug nobody has found yet. This spends
Claude usage; each line prints its own cost.
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CASES = Path(__file__).with_name("cases.json")
TOOLS = ["Read", "Grep", "Glob", *(f"Bash({c}:*)" for c in (
    "git diff", "git show", "git log", "git blame", "git grep", "git status", "grep", "rg", "ls", "cat",
    "head", "tail", "sed -n", "wc", "find", "sort", "python3 -c", "sqlite3 -readonly"))]
TIMEOUT_S = 1200


def parse_report(text: str) -> list[dict] | None:
    """The findings in the report's last json block, or None without one."""
    for block in reversed(re.findall(r"```json\s*(.*?)```", text, re.S)):
        try:
            return json.loads(block)["findings"]
        except (ValueError, KeyError, TypeError):
            continue
    return None


def score_case(case: dict, findings: list[dict] | None) -> str:
    if findings is None:
        return "error"
    if case["kind"] == "quiet":
        return "flagged" if any(f.get("severity") == "important" for f in findings) else "quiet"
    for f in findings:
        text = " ".join(str(v) for v in f.values())
        if any(name in text for name in case["files"]) and all(re.search(t, text, re.I) for t in case["terms"]):
            return "caught"
    return "missed"


def run(case: dict, model: str | None, out: Path) -> dict:
    start = time.monotonic()
    work = Path(tempfile.mkdtemp(prefix=f"replay-{case['id']}-"))
    try:
        sha = subprocess.run(["git", "rev-parse", case["commit"]], cwd=REPO, check=True, capture_output=True, text=True).stdout.strip()
        for cmd in (["init", "-q"], ["fetch", "-q", "--no-tags", "--depth", "20", f"file://{REPO}", sha], ["checkout", "-q", "FETCH_HEAD"]):
            subprocess.run(["git", *cmd], cwd=work, check=True, capture_output=True, text=True)
        (work / ".claude/agents").mkdir(parents=True, exist_ok=True)
        shutil.copy(REPO / ".claude/agents/reviewer.md", work / ".claude/agents/reviewer.md")
        shutil.copy(REPO / "REVIEW.md", work / "REVIEW.md")
        intent = subprocess.run(["git", "log", "-1", "--format=%s%n%n%b"], cwd=work, check=True, capture_output=True, text=True).stdout
        prompt = f"Review the change in HEAD. Print it with `git show HEAD`.\n\nStated intent:\n{intent}"
        cmd = ["claude", "-p", prompt, "--agent", "reviewer", "--output-format", "json", "--setting-sources", "project",
               "--permission-mode", "dontAsk", "--no-session-persistence", "--allowedTools", *TOOLS]
        if model:
            cmd += ["--model", model]
        proc = subprocess.run(cmd, cwd=work, capture_output=True, text=True, timeout=TIMEOUT_S, stdin=subprocess.DEVNULL)
        try:
            events = json.loads(proc.stdout)
            result = events[-1] if isinstance(events, list) else events
        except ValueError:
            result = {"result": f"no output: {proc.stdout[-500:]} {proc.stderr[-500:]}"}
        text = result.get("result") or ""
        cost = result.get("total_cost_usd")
    except subprocess.TimeoutExpired:
        text, cost = f"timed out after {TIMEOUT_S}s", None
    except subprocess.CalledProcessError as e:
        text, cost = f"setup failed: {e.stderr}", None
    finally:
        shutil.rmtree(work, ignore_errors=True)
    (out / f"{case['id']}.md").write_text(text + "\n")
    findings = parse_report(text)
    important = sum(f.get("severity") == "important" for f in findings or [])
    row = {"id": case["id"], "kind": case["kind"], "score": score_case(case, findings), "important": important,
           "cost": cost, "seconds": round(time.monotonic() - start)}
    print(f"{row['score']:8} {row['kind']:11} {row['id']:22} important={important} "
          f"{row['seconds']}s cost={'unknown' if cost is None else f'${cost:.2f}'}", flush=True)
    return row


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--case", action="append")
    ap.add_argument("--model")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--out", type=Path)
    args = ap.parse_args()
    cases = [c for c in json.loads(CASES.read_text()) if not args.case or c["id"] in args.case]
    if not cases:
        sys.exit("no case matches")
    out = args.out or Path(tempfile.mkdtemp(prefix="replay-reports-"))
    out.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(args.jobs) as pool:
        rows = list(pool.map(lambda c: run(c, args.model, out), cases))
    parts = []
    for kind, good in (("bug", "caught"), ("stale_test", "caught"), ("quiet", "quiet")):
        group = [r for r in rows if r["kind"] == kind]
        if group:
            parts.append(f"{kind}={sum(r['score'] == good for r in group)}/{len(group)}")
    errors = sum(r["score"] == "error" for r in rows)
    cost = sum(r["cost"] or 0 for r in rows)
    print(f"REVIEWER {' '.join(parts)} errors={errors} cost=${cost:.2f} reports={out}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
