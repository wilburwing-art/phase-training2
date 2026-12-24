#!/usr/bin/env python3
"""Split the unit tests over CI shards by measured seconds.

.github/unit-test-seconds.json lists the slow classes, and single cases as
Class/test_name. Each goes to the lightest shard, slowest first. Shard 1 runs
the whole bundle minus everything the other shards name, so a class missing
from the file still runs, once.

Usage: unit_shards.py args SHARD COUNT      xcodebuild arguments, one per line
       unit_shards.py measure RAW_LOG       one UNIT-SECONDS line for the CI log
       unit_shards.py refresh RUN_ID...     rewrite the file from green CI runs
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from statistics import median

FILE = Path(__file__).resolve().parents[2] / ".github/unit-test-seconds.json"
BUNDLE = "PhaseTrainingTests"
OTHER = "(other classes)"
LISTED_FROM = 2.0  # a class under this many seconds stays in shard 1
# Run nightly by the slow-grids job.
NIGHTLY = [
    "FilterCompositionTests/test_everyPlannableSportSurvivesInjuryAndEquipmentTogether",
    "SportProfileTests/test_noComplementDayServesDeloadDoseOutsideADeloadWeek",
]
CASE_RE = re.compile(r"Test Case '-\[\w+\.(\w+) (\w+)\]' (?:passed|failed) \(([\d.]+) seconds\)")


def plan(seconds: dict[str, float], count: int) -> list[list[str]]:
    load = [seconds.get(OTHER, 0.0)] + [0.0] * (count - 1)
    shards: list[list[str]] = [[] for _ in range(count)]
    for name, cost in sorted(seconds.items(), key=lambda kv: (-kv[1], kv[0])):
        if name != OTHER:
            i = load.index(min(load))
            shards[i].append(name)
            load[i] += cost
    return shards


def arguments(seconds: dict[str, float], shard: int, count: int) -> list[str]:
    shards = plan(seconds, count)
    mine = shards[shard - 1]
    if shard == 1:
        only, skip = [BUNDLE], [f"{BUNDLE}/{n}" for s in shards[1:] for n in s]
    else:
        only = [f"{BUNDLE}/{n}" for n in mine]
        # A class whose slow case is listed on its own leaves that case out.
        skip = [f"{BUNDLE}/{n}" for s in shards for n in s if "/" in n and n not in mine and n.split("/")[0] in mine]
    # Naming a skipped case for a class this shard does not run is harmless.
    skip += [f"{BUNDLE}/{n}" for n in NIGHTLY]
    return [f"-only-testing:{n}" for n in only] + [f"-skip-testing:{n}" for n in skip]


def measure(log: str, listed: set[str]) -> dict[str, float]:
    out: dict[str, float] = defaultdict(float)
    for cls, case, secs in CASE_RE.findall(log):
        one = f"{cls}/{case}"
        out[one if one in listed else cls] += float(secs)
    return {k: round(v, 2) for k, v in out.items()}


def merge(runs: list[dict[str, float]], listed: set[str]) -> dict[str, float]:
    names = {n for r in runs for n in r}
    mid = {n: round(median([r[n] for r in runs if n in r]), 1) for n in names}
    slow = {n: s for n, s in mid.items() if s >= LISTED_FROM or (n in listed and "/" in n)}
    out = dict(sorted(slow.items(), key=lambda kv: (-kv[1], kv[0])))
    out[OTHER] = round(sum(s for n, s in mid.items() if n not in slow), 1)
    return out


def run_seconds(run_id: str) -> dict[str, float]:
    log = subprocess.run(["gh", "run", "view", run_id, "--log"], capture_output=True, text=True, check=True).stdout
    found: dict[str, float] = {}
    for line in re.findall(r"UNIT-SECONDS (\{.*\})", log):
        found.update(json.loads(line))
    if not found:
        raise SystemExit(f"run {run_id} has no UNIT-SECONDS lines")
    return found


def main(argv: list[str]) -> int:
    seconds = json.loads(FILE.read_text())
    if len(argv) == 3 and argv[0] == "args":
        print("\n".join(arguments(seconds, int(argv[1]), int(argv[2]))))
    elif len(argv) == 2 and argv[0] == "measure":
        print("UNIT-SECONDS " + json.dumps(measure(Path(argv[1]).read_text(errors="replace"), set(seconds))))
    elif len(argv) >= 2 and argv[0] == "refresh":
        with ThreadPoolExecutor(5) as pool:
            merged = merge(list(pool.map(run_seconds, argv[1:])), set(seconds))
        FILE.write_text(json.dumps(merged, indent=2) + "\n")
        print(f"Wrote {FILE.name}: {len(merged) - 1} listed, {round(sum(merged.values()))} s in total")
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
