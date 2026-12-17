# Workout generator 1.5: thin slots for little equipment

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.5.

Files: `db/source/slot_fallbacks.json` (new), `db/source/_schema.sql`, `scripts/db/build_db.py`, `scripts/db/test_build_db.py`, `PhaseTraining/Data/CoachDatabase.swift`, `PhaseTrainingTests/SlotMovementTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A. No `xcodegen generate` (no new Swift file). Must pass: `test_build_db.py`, `SlotMovementTests`, `CoachDatabaseTests`.

## Measured 2026-12-17: kinds with fewer than two movements

Counts are beginner, intermediate, advanced.

| Equipment | Short kinds |
|---|---|
| Bodyweight | squat 1/1/1, hinge 1/1/1, incline push 0/0/0, vertical push 0/1/2, vertical pull 0/0/0, hamstring isolation 0/0/1, quad isolation 0/1/1, lateral delt 0/0/0, rear delt 0/0/0, biceps 0/0/0, triceps 0/2/2, carry 0/0/0 |
| Dumbbells and bench | incline push 1/1/1, vertical pull 0/0/0, hamstring isolation 0/0/1, quad isolation 0/1/1, lateral delt 1/1/1, rear delt 1/1/1, carry 1/1/1 |
| Bands | hinge 1/2/2, incline push 0/0/0, vertical push 0/1/2, vertical pull 0/0/0, hamstring isolation 0/0/1, quad isolation 0/1/1, lateral delt 0/0/0, rear delt 1/1/1, biceps 0/0/0, triceps 1/3/3, carry 0/0/0 |
| Full gym | quad isolation 1/2/2, carry 1/4/5 |

## Decisions

- Fallbacks are per slot kind, in order, in a `slot_fallbacks` table. A template may still name its own (2.1); these are the defaults.
- A fallback must itself have two movements on the same equipment at the same experience. The test checks this for every cell.
- No exercise added. Unlisted candidates that fit the equipment: duplicates of a listed row (Bent-Over Reverse Fly, the myo-rep lateral raise), holds (Wall Sit), flys in a press slot, reverse curls (forearm prime mover) and rehab moves (Banded Terminal Knee Extension).
