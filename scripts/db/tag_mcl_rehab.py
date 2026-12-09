#!/usr/bin/env python3
"""Tag MCL sprain rehab rows from a published grade III MCL rehabilitation protocol.

Backlog 2026-11e 4.23. No catalog exercise carried a prehab or rehab row for MCL sprain (injury 3), so the
audit listed it uncovered for alpine skiing and soccer.

Source at the Phase 4 standard: Logan CA (MD, MBA, MSPT), O'Brien LT (B.Phty, M.Phty (Sports), SCS) and
LaPrade RF (MD, PhD), Int J Sports Phys Ther 2016;11(7):1177-1190, a clinical commentary (level 5) giving the
Steadman Clinic and Howard Head Sports Medicine protocol after grade III MCL reconstruction. Hip abduction
starts at surgery because hip abductor weakness puts a valgus stress on the knee. Closed chain strengthening
starts once effusion is gone, motion passes 115 degrees and weight bearing is full. Table 2 (endurance) and
Table 3 (strength) name the movements mapped here. No prevention trial for MCL sprain turned up in one search
pass, so every row is a rehab role and none is prehab.

Mapping to catalog rows:
  Side-Lying Hip Abduction (1200)  "hip abduction exercises", from surgery           rehab_early
  Leg Press (931)                   "Double leg leg press" 3 x 15, Table 2           rehab_late
  Glute Bridge (1020)               "Double leg bridge" 3 x 15, Table 2              rehab_late
  Single-Leg Romanian Deadlift (108) "Single leg deadlift" 3 x 15, then 3-4 x 12      rehab_late
  Dumbbell Reverse Lunge (1165)     "Reverse lunge with dumb bells" 3-4 x 12, Table 3 rehab_late
  Single-Leg Squat to Box (128)     "Single leg squat" 3-4 x max, Table 3            rehab_late
None of the six carries a contraindicated row for MCL sprain. The paper's Bulgarian jump squat maps to Split
Squat Jump (130), which is contraindicated for MCL sprain and is left alone. "Crab walk with resistance band"
has no catalog row.

Idempotent: an (exercise, injury, role) row already present is skipped.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PATH = REPO_ROOT / "db" / "source" / "exercise_injury_relevance.json"

MCL_SPRAIN = 3
CITE = "Logan, O'Brien and LaPrade, Int J Sports Phys Ther 2016"
URL = "https://pmc.ncbi.nlm.nih.gov/articles/PMC5159640/"

ROWS = [
    (1200, "rehab_early", "Hip abduction from the first days after MCL injury: hip abductor weakness puts a "
                          "valgus stress across the knee"),
    (931, "rehab_late", "Double-leg leg press, 3 x 15, in the endurance phase once swelling is gone and "
                        "weight bearing is full"),
    (1020, "rehab_late", "Double-leg bridge, 3 x 15, in the endurance phase"),
    (108, "rehab_late", "Single-leg deadlift, 3 x 15 in the endurance phase, then 3-4 x 12 loaded"),
    (1165, "rehab_late", "Reverse lunge with dumbbells, 3-4 x 12, in the strength phase; keep the knee from "
                         "falling inward"),
    (128, "rehab_late", "Single-leg squat, 3-4 sets to fatigue, in the strength phase; a controlled single-leg "
                        "squat to 90 degrees is the protocol's test for running"),
]


def main() -> None:
    rows = json.load(PATH.open())
    present = {(r["exercise_id"], r["injury_id"], r["role"]) for r in rows}
    added = 0
    for exercise_id, role, text in ROWS:
        if (exercise_id, MCL_SPRAIN, role) in present:
            continue
        rows.append({
            "exercise_id": exercise_id,
            "injury_id": MCL_SPRAIN,
            "role": role,
            "notes": f"MCL sprain rehab: {text} ({CITE}). Source: {URL}",
        })
        added += 1
    with PATH.open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"added {added} MCL sprain rows")


if __name__ == "__main__":
    main()
