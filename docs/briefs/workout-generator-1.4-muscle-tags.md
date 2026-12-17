# Workout generator 1.4: muscle tag audit on the vetted list

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.4.

Files: `scripts/db/audit_slot_muscles.py` (new), `scripts/db/test_audit_slot_muscles.py` (new), `db/source/exercise_muscles.json`, `PhaseTraining/Resources/coach.db`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A. This session runs `xcodegen generate`. Must pass: the audit, its Python tests, `SetLedgerTests`, and the classes that read muscle tags.

## Measured 2026-12-17

24 of 199 rows flagged. No row lacked a primary.

## Rulings

- Each slot kind names the muscles it is for and the other primaries it may have. The rules sit in `KIND_MUSCLES`.
- Tags are counted one by one, so three back tags on a row are a flag even though the ledger folds them into one bucket. Rhomboids go to secondary on nine rows, which matches Seated Cable Row and T-Bar Row and leaves every bucket total alone.
- Where a near twin already had the narrower tag, the flagged row now matches it: Push Up (Knees) to Push-Up, Body Row to Inverted Row, Single-Leg Hip Thrust to Barbell Hip Thrust, Dumbbell Reverse Fly to Cable Reverse Fly, Bench Dip to Triceps Dip (Assisted), Overhead Sandbag Carry to the plate carry.
- Front Plank loses its `core` tag. It is the parent of the two abdominal tags that stay.
- Conventional, block and rack pulls and the trap bar deadlift keep three primaries. The recovery gate (`WorkoutGenerator.primaryMuscleBuckets`) blocks on primaries, and `SorenessSelectionTests` pins the trap bar and conventional tags.
- Chin-Up keeps biceps as a primary.
- A stale exception fails the audit, so the list cannot outlive its reasons.

Missing or wrong secondaries are outside this item: see 1.11.
