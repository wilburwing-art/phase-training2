#!/usr/bin/env python3
"""Check the muscle tags of every movement in slot_movements.json.

The weekly set ledger gives one set per primary and half a set per secondary,
and the recovery gate blocks on primaries, so a wrong primary on a vetted
movement miscounts the week. A row is flagged when it has:
  - no primary
  - three or more primaries
  - no primary among the muscles its slot kind is for
  - a primary outside the muscles that kind may train as a prime mover
  - no primary or secondary among the helpers every movement of the kind uses
  - a secondary outside the muscles that kind works. Muscles that only brace are
    stabilizers, which the ledger does not count.

Read-only. Reads db/source/*.json. Exit code 1 on any flag that has no entry in
EXCEPTIONS or SECONDARY_EXCEPTIONS, and on an exception whose row is no longer flagged.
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

BICEPS = {"biceps", "brachialis", "brachioradialis"}
FRONT_DELT = {"shoulders", "delt-anterior"}
LOWER_BACK = {"erector-lumbar"}

# kind: ([helpers: at least one tag from each set], other secondaries it may have).
# The kind's own primaries are always allowed as secondaries.
# Three muscles some rows of a kind carried and others did not are stabilizers
# on every row of the kind (2026-12 1.17), the way pull-ups already tag grip:
#   - grip on a hinge holds the bar and does not move it
#   - calves on a single-leg lift finish the step and do not drive it
#   - rear delts on a horizontal pull: as a secondary on all 22 rows they put the
#     WeeklySetBandsTests size and strength weeks at 12.0 shoulder sets against a
#     ceiling of 12, and the rear-delt slot already trains them directly
KIND_HELPERS = {
    "squat": ([GLUTES], HAMSTRINGS | {"adductors"}),
    "hinge": ([HAMSTRINGS, GLUTES, LOWER_BACK], BACK | QUADS | {"adductors"}),
    "horizontal-push": ([FRONT_DELT, {"triceps"}], set()),
    "incline-push": ([FRONT_DELT, {"triceps"}], set()),
    "horizontal-pull": ([BICEPS], set()),
    "vertical-push": ([{"triceps"}], set()),
    "vertical-pull": ([BICEPS], set()),
    "single-leg": ([QUADS, GLUTES, HAMSTRINGS], set()),
    "hamstring-isolation": ([], GLUTES | LOWER_BACK),
    "quad-isolation": ([], set()),
    "glute": ([HAMSTRINGS], set()),
    "lateral-delt": ([], set()),
    "rear-delt": ([BACK], set()),
    "biceps": ([], set()),
    "triceps": ([], CHEST | FRONT_DELT),
    "calf": ([], set()),
    "core": ([], GRIP),
    "carry": ([], GLUTES | {"biceps", "triceps"}),
}

# (slug, slot kind): why the flagged tags are right.
THREE_PRIME_MOVERS = ("{} all work as prime movers, and the recovery gate reads primaries: a demoted one "
                      "would let this lift into a session that blocks that muscle")
EXCEPTIONS = {
    ("conventional-deadlift", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("dumbbell-deadlift", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("block-pull-deadlift", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("rack-pull-barbell", "hinge"): THREE_PRIME_MOVERS.format("lower back, hamstrings and glutes"),
    ("trap-bar-deadlift", "hinge"): THREE_PRIME_MOVERS.format("quads, hamstrings and glutes"),
    ("chin-up", "vertical-pull"): "the underhand grip at full bodyweight makes the biceps a prime mover",
}

# Kept apart from EXCEPTIONS, so a reason for the primaries never hides a
# secondary flag on the same row.
SIDEWAYS = "a sideways squat: the adductors, already a primary, do the work the hamstrings do in a forward lunge"
SECONDARY_EXCEPTIONS = {
    ("cable-straight-arm-pulldown", "vertical-pull"): "the elbow stays fixed, so the biceps do not pull",
    ("cossack-squat", "single-leg"): SIDEWAYS,
    ("lateral-lunge", "single-leg"): SIDEWAYS,
    ("hip-abduction-machine", "glute"): "the hip moves sideways, so the hamstrings do not extend it",
}


def vetted(source_dir=None):
    """(slug, slot kind, {role: muscle slugs}) for every slot_movements row."""
    source_dir = Path(source_dir or SOURCE_DIR)

    def load(name):
        return json.loads((source_dir / f"{name}.json").read_text())

    slug_of = {m["id"]: m["slug"] for m in load("muscle_groups")}
    tags = {}
    for row in load("exercise_muscles"):
        roles = tags.setdefault(row["exercise_id"], {})
        roles.setdefault(row["role"], set()).add(slug_of[row["muscle_group_id"]])
    return [(row["slug"], row["slot_kind"], tags.get(row["exercise_id"], {}))
            for row in load("slot_movements")]


def flags(source_dir=None):
    """{(slug, slot kind): [problem, ...]} for every row with a primary problem."""
    found = {}
    for slug, kind, roles in vetted(source_dir):
        target, also = KIND_MUSCLES[kind]
        have = roles.get("primary", set())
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
            found[(slug, kind)] = problems
    return found


def secondary_flags(source_dir=None):
    """{(slug, slot kind): [problem, ...]} for every row with a secondary problem."""
    found = {}
    for slug, kind, roles in vetted(source_dir):
        helpers, extra = KIND_HELPERS[kind]
        secondary = roles.get("secondary", set())
        credited = roles.get("primary", set()) | secondary
        problems = [f"no primary or secondary among {', '.join(sorted(group))}"
                    for group in helpers if not credited & group]
        outside = secondary - set().union(*KIND_MUSCLES[kind], *helpers, extra)
        if outside:
            problems.append(f"secondary outside a {kind} slot: {', '.join(sorted(outside))}")
        if problems:
            found[(slug, kind)] = problems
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
    lines = report(flags(), EXCEPTIONS) + report(secondary_flags(), SECONDARY_EXCEPTIONS)
    for line in lines:
        print(line)
    print(f"{total} rows checked, {len(EXCEPTIONS) + len(SECONDARY_EXCEPTIONS)} exceptions, {len(lines)} problems")
    sys.exit(1 if lines else 0)


if __name__ == "__main__":
    main()
