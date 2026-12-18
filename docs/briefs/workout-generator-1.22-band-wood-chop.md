# Workout generator 1.22: band rows for the other cable chops and rotations

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.22.

Files: `db/source/exercises.json`, `exercise_equipment.json`, `exercise_movement_patterns.json`, `exercise_muscles.json`, `slot_movements.json`, `PhaseTraining/Resources/coach.db`, `PhaseTrainingTests/SlotMovementTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A. No new Swift file. Must pass: `SlotMovementTests`, `FilterCompositionTests`, `AuthoredRoutineTests`.

## Rulings

- New row Band Wood Chop (High-to-Low) (1227), core slot, beginner, `band-medium` required: a chop drives more load than a Pallof press, so the light band used by 1225 and 1226 is too little. Patterns and muscles copy 115 (trunk rotation; external and internal obliques). Same swap group `rotation_unilateral_cable`. First cue names the door anchor, per 1.12.
- 127, 311 and 764 get no band row. None is on `slot_movements`, so a generated day never serves them, and sport days serve them as written from authored routines. The same holds for the other cable chops in the swap group (349, 350, 374, 413, 429).
- `swap_group` is read by no Swift code (`grep -rn "swap_group\|swapGroup" PhaseTraining Shared` prints nothing), so the shared group documents intent only.
- Sport and injury relevance rows are not copied (115 has 27 sport rows), so sport-day selection is unchanged. `image_source` is null; 1.23 owns thumbnails.
