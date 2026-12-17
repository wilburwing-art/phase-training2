#!/usr/bin/env python3
"""Check the muscle tags of every movement in slot_movements.json.

The weekly set ledger gives one set per primary and half a set per secondary,
and the recovery gate blocks on primaries, so a wrong primary on a vetted
movement miscounts the week. A row is flagged when it has:
  - no primary
  - three or more primaries
  - no primary among the muscles its slot kind is for
  - a primary outside the muscles that kind may train as a prime mover

Read-only. Reads db/source/*.json. Exit code 1 on any flag that has no entry in
EXCEPTIONS, and on an exception whose row is no longer flagged.
"""

import json
import sys
from pathlib import Path

SOURCE_DIR = Path(__file__).resolve().parents[2] / "db" / "source"

CHEST = {"chest", "pec-major-sternal", "pec-major-clav"}
BACK = {"back", "lats", "traps", "upper-traps", "mid-traps", "lower-traps", "rhomboids", "teres-major"}
QUADS = {"quadriceps", "rectus-femoris"}
HAMSTRINGS = {"hamstrings", "biceps-femoris"}
GLUTES = {"glutes", "glute-max", "glute-med"}
TRUNK = {"core", "rectus-abdominis", "external-obliques", "internal-obliques", "transverse-abdominis"}
GRIP = {"grip-crush", "grip-support", "forearm-flexors"}

# kind: (at least one primary from here, other primaries the kind may have)
KIND_MUSCLES = {
    "squat": (QUADS, GLUTES),
    "hinge": (HAMSTRINGS | GLUTES, {"erector-lumbar"}),
    "horizontal-push": (CHEST, {"triceps"}),
    "incline-push": ({"pec-major-clav"}, set()),
    "horizontal-pull": (BACK, set()),
    "vertical-push": ({"shoulders", "delt-anterior"}, {"delt-lateral"}),
    "vertical-pull": ({"lats"}, BACK),
    "single-leg": (QUADS | GLUTES, {"adductors"}),
    "hamstring-isolation": (HAMSTRINGS, set()),
    "quad-isolation": (QUADS, set()),
    "glute": (GLUTES, set()),
    "lateral-delt": ({"delt-lateral"}, set()),
    "rear-delt": ({"delt-posterior"}, {"rotator-cuff"}),
    "biceps": ({"biceps", "brachialis"}, {"brachioradialis"}),
    "triceps": ({"triceps"}, set()),
    "calf": ({"gastrocnemius", "soleus", "calves"}, set()),
    "core": (TRUNK, {"hip-flexors"}),
    "carry": (TRUNK | GRIP | {"traps", "shoulders"}, set()),
}

# (slug, slot kind): why the flagged tags are right.
THREE_PRIME_MOVERS = ("{} all work as prime movers, and the recovery gate reads primaries: a demoted one "
                      "would let this lift into a session that blocks that muscle")
EXCEPTIONS = {
    ("conventional-deadlift", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("block-pull-deadlift", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("rack-pull-barbell", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("trap-bar-deadlift", "hinge"): THREE_PRIME_MOVERS.format("quads, hamstrings and glutes"),
    ("chin-up", "vertical-pull"): "the underhand grip at full bodyweight makes the biceps a prime mover",
}


def flags(source_dir=None):
    """{(slug, slot kind): [problem, ...]} for every flagged row."""
    source_dir = Path(source_dir or SOURCE_DIR)

    def load(name):
        return json.loads((source_dir / f"{name}.json").read_text())

    slug_of = {m["id"]: m["slug"] for m in load("muscle_groups")}
    primaries = {}
    for row in load("exercise_muscles"):
        if row["role"] == "primary":
            primaries.setdefault(row["exercise_id"], set()).add(slug_of[row["muscle_group_id"]])

    found = {}
    for row in load("slot_movements"):
        kind = row["slot_kind"]
        target, also = KIND_MUSCLES[kind]
        have = primaries.get(row["exercise_id"], set())
        problems = []
        if not have:
            problems.append("no primary")
        else:
            if len(have) >= 3:
                problems.append(f"{len(have)} primaries: {', '.join(sorted(have))}")
            if not have & target:
                problems.append(f"no primary a {kind} slot is for: {', '.join(sorted(have))}")
            outside = have - target - also
            if outside:
                problems.append(f"primary outside a {kind} slot: {', '.join(sorted(outside))}")
        if problems:
            found[(row["slug"], kind)] = problems
    return found


def report(found, exceptions):
    """Lines that fail the audit: unexplained flags, then stale exceptions."""
    lines = [f"{slug} ({kind}): {p}" for (slug, kind), problems in found.items()
             if (slug, kind) not in exceptions for p in problems]
    lines += [f"{slug} ({kind}): exception no longer needed, remove it"
              for slug, kind in exceptions if (slug, kind) not in found]
    return lines


def main():
    total = len(json.loads((SOURCE_DIR / "slot_movements.json").read_text()))
    if not total:
        sys.exit("slot_movements.json is empty: nothing was checked")
    lines = report(flags(), EXCEPTIONS)
    for line in lines:
        print(line)
    print(f"{total} rows checked, {len(EXCEPTIONS)} exceptions, {len(lines)} problems")
    sys.exit(1 if lines else 0)


if __name__ == "__main__":
    main()
