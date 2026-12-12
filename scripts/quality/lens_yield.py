#!/usr/bin/env python3
"""Per-lens yield for /retro: which /gaps lenses find work that ships and holds.

Reads docs/gap-lens-yield.md (one row per lens per /gaps run) and every
docs/PLAN-gap-backlog-*.md build item whose bold title carries `lens <name>`.
For each tagged item it finds the commit that ticked it and counts rework:
a later commit whose subject names the item (`11c 7.1`) and says fix,
regression, revert or broke, skipping `backlog:` doc commits.

Usage: python3 scripts/quality/lens_yield.py [--repo PATH] [--runs N]
--runs limits the ledger to each lens's last N runs (default 4).
Prints a markdown table and one BASELINE line per lens.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from collections import defaultdict
from dataclasses import dataclass, field
from pathlib import Path

LENSES = ["feature", "signals", "competitive", "reach", "screens", "accessibility", "generator", "coverage"]
ITEM_RE = re.compile(r"^\s*- \[([ x])\] \*\*(\d+\.\d+[a-z]?) [^*]*?\blens ([a-z+]+)\)")
REWORK_RE = re.compile(r"\b(fix|fixes|fixed|regress\w*|revert\w*|broke\w*)\b", re.I)
MIN_TAGGED = 3  # fewer tagged items than this settles nothing for a lens


@dataclass
class Item:
    backlog: str  # e.g. 2026-11c
    item_id: str
    ticked: bool
    lenses: list[str]
    tick_commit: str | None = None
    rework: list[str] = field(default_factory=list)

    @property
    def ref(self) -> str:  # how commit subjects name it: "11c 7.1"
        return f"{self.backlog.split('-', 1)[1]} {self.item_id}"


def git(repo: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, check=True).stdout


def parse_ledger(text: str) -> list[dict]:
    rows = []
    for line in text.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 8 or not re.match(r"\d{4}-\d{2}-\d{2}$", cells[0]):
            continue
        date, commit, lens, produced, survived, queued, backlog, baseline = cells
        rows.append({"date": date, "lens": lens, "produced": int(produced), "survived": int(survived),
                     "queued": None if queued == "n/a" else int(queued), "backlog": backlog, "baseline": baseline})
    return rows


def parse_items(backlog: str, text: str) -> list[Item]:
    items = []
    for line in text.splitlines():
        m = ITEM_RE.match(line)
        if m:
            items.append(Item(backlog, m.group(2), m.group(1) == "x", m.group(3).split("+")))
    return items


def is_rework(subject: str, ref: str) -> bool:
    if subject.lower().startswith("backlog:"):
        return False
    return re.search(rf"(?<![\w.]){re.escape(ref)}(?![\w.])", subject) is not None and REWORK_RE.search(subject) is not None


def trace(repo: Path, item: Item, path: str) -> None:
    if not item.ticked:
        return
    hashes = git(repo, "log", "--reverse", "--format=%H", "-S", f"[x] **{item.item_id} ", "--", path).split()
    if not hashes:
        return
    item.tick_commit = hashes[0]
    for line in git(repo, "log", "--format=%h %s", f"{item.tick_commit}..HEAD").splitlines():
        h, _, subject = line.partition(" ")
        if is_rework(subject, item.ref):
            item.rework.append(h)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    ap.add_argument("--runs", type=int, default=4)
    args = ap.parse_args()
    repo = args.repo

    ledger = parse_ledger((repo / "docs/gap-lens-yield.md").read_text())
    by_lens: dict[str, list[dict]] = defaultdict(list)
    for r in ledger:
        by_lens[r["lens"]].append(r)

    items: list[Item] = []
    for f in sorted((repo / "docs").glob("PLAN-gap-backlog-*.md")):
        backlog = f.stem.removeprefix("PLAN-gap-backlog-")
        for it in parse_items(backlog, f.read_text()):
            trace(repo, it, str(f.relative_to(repo)))
            items.append(it)

    print(f"| Lens | Runs | Produced | Survived | Survival | Tagged items | Ticked | Reworked | Held |")
    print("|---|---|---|---|---|---|---|---|---|")
    baselines = []
    for lens in LENSES:
        runs = by_lens.get(lens, [])[-args.runs:]
        produced = sum(r["produced"] for r in runs)
        survived = sum(r["survived"] for r in runs)
        survival = f"{survived / produced:.0%}" if produced else "n/a"
        mine = [i for i in items if lens in i.lenses]
        ticked = [i for i in mine if i.ticked]
        reworked = [i for i in ticked if i.rework]
        held = len(ticked) - len(reworked)
        print(f"| {lens} | {len(runs)} | {produced} | {survived} | {survival} | {len(mine)} | {len(ticked)} | {len(reworked)} | {held} |")
        verdict = "too few to judge" if len(mine) < MIN_TAGGED else f"held_per_produced={held / produced:.2f}" if produced else "no runs"
        baselines.append(f"BASELINE lens_yield {lens}: runs={len(runs)} produced={produced} survived={survived} "
                         f"tagged={len(mine)} ticked={len(ticked)} reworked={len(reworked)} {verdict}")

    reworked_all = [i for i in items if i.rework]
    if reworked_all:
        print("\nReworked items:")
        for i in reworked_all:
            print(f"- {i.ref} (lens {'+'.join(i.lenses)}): ticked {i.tick_commit[:8]}, rework {', '.join(i.rework)}")
    untagged = sum(1 for f in (repo / "docs").glob("PLAN-gap-backlog-*.md")
                   for line in f.read_text().splitlines() if re.match(r"^\s*- \[[ x]\] \*\*\d+\.\d+", line)) - len(items)
    print(f"\nUntagged items (before lens tags, not counted): {untagged}")
    print("\n".join(baselines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
