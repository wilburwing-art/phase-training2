# Workout generator 1.12: one rule for band anchors

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.12.

Files: `db/source/exercise_equipment.json`, `db/source/exercises.json`, `PhaseTraining/Resources/coach.db`, `PhaseTrainingTests/SlotMovementTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A. No new Swift file. Must pass: `SlotMovementTests`, `FilterCompositionTests`, `AuthoredRoutineTests`, and the classes that read equipment.

## Rulings

- A door anchor counts as part of a band set (the item's default). A movement that pulls a band down from overhead requires the band alone, and its first cue names the anchor: a door anchor or a bar.
- Kneeling Pulldown (1039) and the underhand pulldown (1048) drop `pull-up-bar`. Band Tricep Pushdown (1142) keeps its equipment, loses the straight bar from its instructions, and moves from the gym environment to anywhere, like the other two.
- The vertical-pull fallback stays in `slot_fallbacks`: a bodyweight user still has no vertical pull.
- Band-assisted dips keep `dip-station`. The station is what the user dips on, so the anchor rule does not reach them.
