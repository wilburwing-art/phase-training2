# Workout generator 1.3: vetted movements per slot

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.3.

Files: `db/source/slot_movements.json` (new), `db/source/_schema.sql`, `scripts/db/build_db.py`, `scripts/db/test_build_db.py`, `PhaseTraining/Data/SlotMovement.swift` (new), `PhaseTraining/Data/CoachDatabase.swift`, `PhaseTrainingTests/SlotMovementTests.swift` (new).
Skills: `phase-training-coachdb-add-exercise-source-pipeline`, `phase-training-staples-broad-vs-canonical`.
Slot A. This session runs `xcodegen generate`. Must pass: `test_build_db.py`, `SlotMovementTests`, `CoachDatabaseTests`.

## Rules for the list

- One kind per exercise today. The key allows more.
- Strength modality only. Power, plyometric, drill, prehab and elite rows stay out, and so do moves named for a sport or a rehab protocol.
- Near-duplicate catalog rows (Skull Crusher and its three named versions, the two strict presses) keep one entry per implement.
- Lead is a barbell-class lift with small load steps. Vertical pull has one lead (weighted pull-up, advanced). Single leg and every isolation kind have none, so a template slot that asks for a lead must accept a main.
- Minimum experience: rows from the `general-fitness` pool keep the gate they are served with today, so beginners still get barbell basics. Others take the catalog difficulty.
- Stricter than that rule: front squat, and the bodyweight moves that cannot be made lighter (pike, diamond and close-grip push-up), start at intermediate. Barbell lunges do too.
- General-fitness rows left out: Triceps Extension (same as the overhead one), Skull Crusher (the catalog lists its weights as optional), Landmine Rotation (power).
- Rows whose equipment tag would offer a machine or bench lift to someone without it stay out until 1.9 fixes the tag. Trap Bar Deadlift is the exception: it is tagged `barbell`, and the app already serves it on that tag.

Nothing in the app reads the list yet; 1.4, 1.5 and phase 2 do.
