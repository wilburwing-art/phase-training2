#!/usr/bin/env python3
"""Blind review pack: written and generated sessions, shuffled, one format.

Build (the sessions come from ReviewPackTests):
  TEST_RUNNER_REVIEW_PACK_OUT=/tmp/sessions.json xcodebuild test ... \\
    -only-testing:PhaseTrainingTests/ReviewPackTests
  python3 scripts/eval/review_pack.py --build /tmp/sessions.json

Writes scripts/eval/review/pack.md for the reviewer to fill in, and key.json,
which says where each page came from. The reviewer must not open key.json.

Score, once every page is filled in:
  python3 scripts/eval/review_pack.py --score

Exits 0 on a pass, 1 on a fail and 2 when it cannot score. A pass is a
generated mean at least the written mean and no generated session marked.
"""
import argparse
import json
import random
import re
import secrets
import sys
from pathlib import Path

DEFAULT_DIR = Path(__file__).resolve().parent / "review"
SOURCES = ("written", "generated")
SCORE_LINE = "Score, 1 to 5:"
MARK_LINE = "No coach would write this, yes or no:"

INTRO = f"""# Blind review

{{count}} sessions, one per page. Some a person wrote and some the app built.
Do not open `key.json` until every page is filled in.

On each page, type after the two colons:

- `{SCORE_LINE}` 5 is a session you would do as it stands, 1 is one you would not.
- `{MARK_LINE}` yes if something in it is a mistake no coach would make.

A session can be one day of a split, so judge the day and not the week. Warm-ups,
effort, loads and notes are left off every page.

When done, run `python3 scripts/eval/review_pack.py --score`.
"""


class PackError(Exception):
    """The pack cannot be built or scored."""


def reps_text(reps):
    """The same words for the same reps, whichever source wrote them."""
    text = re.sub(r"\s*[\u2013\u2014]\s*", "-", reps.strip())
    text = re.sub(r"(?<=\d)\s*(?:seconds|secs|sec|s)\b", " sec", text)
    text = re.sub(r"(?<=\d)\s*(m|ft)\b", r" \1", text)
    return re.sub(r"\s*(?:/\s*|\b(?:per|each)\s+)(?:side|leg|arm)\b", " per side", text)


def rest_text(seconds):
    if seconds < 60:
        return f"{seconds} sec"
    minutes, left = divmod(seconds, 60)
    return f"{minutes} min" + (f" {left} sec" if left else "")


def shuffled(sessions, seed):
    """The sessions in a random order with no pair on neighbouring pages."""
    rng = random.Random(seed)
    order = list(sessions)
    for _ in range(10_000):
        rng.shuffle(order)
        if all(a["pair"] != b["pair"] for a, b in zip(order, order[1:])):
            return order
    raise PackError("no order keeps the pairs apart")


def page(number, session):
    """Only what both sources have. Titles and sources stay in the key."""
    rows = "\n".join(
        f"| {r['name']} | {r['sets']} | {reps_text(r['reps'])} | {rest_text(r['rest'])} |"
        for r in session["exercises"])
    return f"""---

## Session {number}

{session['goal']}. {session['level']}. {session['equipment']}. About {session['minutes']} minutes.

| Exercise | Sets | Reps | Rest |
|---|---|---|---|
{rows}

{SCORE_LINE}

{MARK_LINE}
"""


def build(sessions, seed):
    """(pack text, key)"""
    counts = {s: sum(x["source"] == s for x in sessions) for s in SOURCES}
    if not sessions or counts["written"] != counts["generated"] or sum(counts.values()) != len(sessions):
        raise PackError(f"need as many written as generated sessions, got {counts} of {len(sessions)}")
    order = shuffled(sessions, seed)
    pack = "\n".join([INTRO.format(count=len(order))] + [page(n, s) for n, s in enumerate(order, 1)])
    key = {"seed": seed, "pages": {
        str(n): {k: s[k] for k in ("source", "origin", "pair")} for n, s in enumerate(order, 1)}}
    return pack, key


def answers(pack):
    """Page number to (score text, mark text), blank where nothing is typed."""
    parts = re.split(r"^## Session (\d+)\s*$", pack, flags=re.M)

    def typed(label, body):
        found = re.search(rf"^{re.escape(label)}[ \t]*(.*)$", body, flags=re.M)
        return found.group(1).strip() if found else ""

    return {n: (typed(SCORE_LINE, body), typed(MARK_LINE, body)) for n, body in zip(parts[1::2], parts[2::2])}


def score(pack, key):
    """(report lines, passed)"""
    given, pages = answers(pack), key["pages"]
    if set(given) != set(pages):
        raise PackError("the pack and the key hold different pages")
    problems = []
    for n, (points, mark) in given.items():
        if points not in {"1", "2", "3", "4", "5"}:
            problems.append(f"session {n}: score is '{points}', needs 1 to 5")
        if mark.lower() not in {"yes", "no", "y", "n"}:
            problems.append(f"session {n}: mark is '{mark}', needs yes or no")
    if problems:
        raise PackError("\n".join(problems))

    mean, marked = {}, {}
    for source in SOURCES:
        mine = [n for n in given if pages[n]["source"] == source]
        mean[source] = sum(int(given[n][0]) for n in mine) / len(mine)
        marked[source] = [n for n in mine if given[n][1].lower().startswith("y")]
    lines = [f"{source}: mean {mean[source]:.2f}, {len(marked[source])} marked" for source in SOURCES]
    lines += [f"marked: session {n}, {source}, {pages[n]['origin']}" for source in SOURCES for n in marked[source]]
    passed = mean["generated"] >= mean["written"] and not marked["generated"]
    return lines + ["PASS" if passed else "FAIL"], passed


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--build", metavar="SESSIONS_JSON", type=Path)
    action.add_argument("--score", action="store_true")
    parser.add_argument("--dir", type=Path, default=DEFAULT_DIR)
    parser.add_argument("--seed", type=int, help="random by default; recorded in key.json")
    args = parser.parse_args(argv)
    pack_file, key_file = args.dir / "pack.md", args.dir / "key.json"
    try:
        if args.build:
            if pack_file.exists() and any(any(a) for a in answers(pack_file.read_text()).values()):
                raise PackError(f"{pack_file} has answers in it. Move it away first.")
            seed = secrets.randbelow(2**32) if args.seed is None else args.seed
            pack, key = build(json.loads(args.build.read_text()), seed)
            args.dir.mkdir(parents=True, exist_ok=True)
            pack_file.write_text(pack)
            key_file.write_text(json.dumps(key, indent=2) + "\n")
            print(f"wrote {pack_file} and {key_file}, {len(key['pages'])} sessions")
            return 0
        lines, passed = score(pack_file.read_text(), json.loads(key_file.read_text()))
        print("\n".join(lines))
        return 0 if passed else 1
    except (PackError, OSError) as error:
        print(error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
