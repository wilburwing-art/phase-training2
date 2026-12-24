#!/usr/bin/env python3
"""How long a push to main waits for the `test` workflow, and where the time goes.

Reads green push runs through `gh`. Wall time is run start to the last job's
end, so it includes waiting for a runner. Failed and cancelled runs are
counted and left out of the percentiles. Percentiles are nearest-rank.

Usage: python3 scripts/quality/ci_time.py [--days 7] [--branch main] [--target 300]
       [--pin docs/QUEUE.md]
--pin adds one tuning item under "## Pinned" when p90 is at or over the
target, unless one is already there or three pins exist.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import subprocess
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path

MIN_RUNS = 5  # fewer green runs than this give no verdict
MAX_PINS = 3
PIN_MARK = "**CI time:"


def percentile(values: list[float], q: float) -> float:
    ordered = sorted(values)
    return ordered[max(0, math.ceil(q * len(ordered)) - 1)]


def clock(seconds: float) -> str:
    sign = "-" if seconds < 0 else ""
    s = abs(round(seconds))
    return f"{sign}{s // 60}:{s % 60:02d}"


def when(stamp: str) -> datetime:
    return datetime.fromisoformat(stamp.replace("Z", "+00:00"))


def seconds_between(start: str, end: str) -> float:
    return (when(end) - when(start)).total_seconds()


def wall_seconds(run: dict, jobs: list[dict]) -> float:
    ran = [j for j in jobs if j["conclusion"] != "skipped"]
    return max(seconds_between(run["run_started_at"], j["completed_at"]) for j in ran)


def phases(jobs_by_run: list[list[dict]]) -> dict[tuple[str, str], list[float]]:
    out: dict[tuple[str, str], list[float]] = defaultdict(list)
    for jobs in jobs_by_run:
        for job in jobs:
            for step in job.get("steps") or []:
                if step["conclusion"] == "success":
                    out[(job["name"], step["name"])].append(seconds_between(step["started_at"], step["completed_at"]))
    return out


def gh(path: str) -> dict:
    return json.loads(subprocess.run(["gh", "api", path], capture_output=True, text=True, check=True).stdout)


def fetch_runs(repo: str, branch: str, since: datetime) -> list[dict]:
    runs: list[dict] = []
    for page in range(1, 11):  # the API stops at 1,000 results
        got = gh(f"repos/{repo}/actions/workflows/test.yml/runs?branch={branch}&event=push&per_page=100&page={page}"
                 f"&created=%3E%3D{since:%Y-%m-%dT%H:%M:%SZ}")["workflow_runs"]
        runs += got
        if len(got) < 100:
            break
    return runs


def fetch_jobs(repo: str, run: dict) -> list[dict]:
    return gh(f"repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")["jobs"]


def pin(text: str, p90: float, target: float, slowest: str) -> str | None:
    """QUEUE.md with a tuning pin added, or None when no pin should be added."""
    m = re.search(r"^## Pinned\n(.*?)(?=^## )", text, re.M | re.S)
    if not m:
        raise ValueError("no '## Pinned' section")
    pins = re.findall(r"^\s*(?:[-*]|\d+\.) ", m[1], re.M)
    if PIN_MARK in m[1] or len(pins) >= MAX_PINS:
        return None
    line = (f"- {PIN_MARK} bring main push p90 under {clock(target)}.** It was {clock(p90)} last week; slowest step "
            f"{slowest}. Read `python3 scripts/quality/ci_time.py`, fix the largest phase, keep every test case.\n")
    return text[:m.end(1)].rstrip("\n") + "\n\n" + line + "\n" + text[m.end(1):]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="wilburwing-art/phase-training2")
    ap.add_argument("--branch", default="main")
    ap.add_argument("--days", type=int, default=7)
    ap.add_argument("--target", type=float, default=300)
    ap.add_argument("--pin", type=Path)
    args = ap.parse_args()

    now = datetime.now(timezone.utc)
    split = now - timedelta(days=args.days)
    runs = fetch_runs(args.repo, args.branch, now - timedelta(days=2 * args.days))
    green = [r for r in runs if r["conclusion"] == "success"]
    with ThreadPoolExecutor(8) as pool:
        jobs = list(pool.map(lambda r: fetch_jobs(args.repo, r), green))
    walls = [wall_seconds(r, j) for r, j in zip(green, jobs)]
    this = [i for i, r in enumerate(green) if when(r["created_at"]) >= split]
    last = [i for i in range(len(green)) if i not in set(this)]
    others = defaultdict(int)
    for r in runs:
        if when(r["created_at"]) >= split and r["conclusion"] != "success":
            others[r["conclusion"] or r["status"]] += 1

    print(f"Green pushes to {args.branch}, last {args.days} days: {len(this)}"
          + "".join(f", {k} {n}" for k, n in sorted(others.items())))
    if not this:
        print("CI-TIME verdict=none")
        return 0
    now_walls = [walls[i] for i in this]
    p90 = percentile(now_walls, 0.9)
    print(f"p50 {clock(percentile(now_walls, 0.5))}, p90 {clock(p90)}, max {clock(max(now_walls))}, target p90 under {clock(args.target)}")
    if last:
        before = percentile([walls[i] for i in last], 0.9)
        print(f"p90 the {args.days} days before: {clock(before)} over {len(last)} runs (change {clock(p90 - before)})")
    steps = sorted(phases([jobs[i] for i in this]).items(), key=lambda kv: -percentile(kv[1], 0.9))
    print("Slowest steps by p90:")
    for (job, step), v in steps[:8]:
        print(f"  {clock(percentile(v, 0.9))} p90, {clock(percentile(v, 0.5))} p50  {job} / {step}")
    verdict = "none" if len(this) < MIN_RUNS else "over" if p90 >= args.target else "ok"
    print(f"CI-TIME verdict={verdict} p90={round(p90)} n={len(this)}")
    if args.pin and verdict == "over":
        text = pin(args.pin.read_text(), p90, args.target, " / ".join(steps[0][0]))
        if text is None:
            print("Pin skipped: one is open or three pins exist.")
        else:
            args.pin.write_text(text)
            print(f"Pinned a tuning item in {args.pin}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
