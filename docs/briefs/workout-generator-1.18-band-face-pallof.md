# Workout generator 1.18: cable or band lifts reach a bands-only user

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.18.

Files: `db/source/exercises.json`, `exercise_equipment.json`, `exercise_movement_patterns.json`, `exercise_muscles.json`, `slot_movements.json`, `PhaseTraining/Resources/coach.db`, `PhaseTrainingTests/SlotMovementTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A. No new Swift file, no `xcodegen generate`. Must pass: `SlotMovementTests`, `FilterCompositionTests`, `AuthoredRoutineTests`.

## Rulings

- The item's default: a band row per lift. No band face pull or band Pallof press existed (searched names for "face pull", "pallof", "chop", "anti-rotation").
- New rows: Band Face Pull (1225, rear-delt) and Band Pallof Press (1226, core), both accessory, beginner, `band-light` required. Muscles and movement patterns copy 24 and 63. Same swap group as the cable row, so one session does not serve both.
- First cue names the anchor, per the 1.12 rule: a door anchor in a closed door, or a post.
- 24 keeps its name "Face Pull (Cable or Band)": a rename restarts PRs and affinity (name-keyed history). It still requires the cable.
- Sport and injury relevance rows are not copied, so sport-day selection is unchanged. `image_source` is null: no thumbnails generated in this item (API spend), and the sync guard accepts null rows.
