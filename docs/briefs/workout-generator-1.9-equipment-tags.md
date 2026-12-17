# Workout generator 1.9: equipment tags that offer the wrong lift

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.9.

Files: `db/source/exercise_equipment.json`, `db/source/slot_movements.json`, `PhaseTraining/Resources/coach.db`, `PhaseTrainingTests/SlotMovementTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A. No new Swift file, so no `xcodegen generate`. Must pass: `SlotMovementTests`, `FilterCompositionTests`, `AuthoredRoutineTests`, and the classes that read equipment or the trap bar.

## Rulings

- Machine Chest-Supported Row and Seated Calf Raise need `iso-lateral-machine`, the tag Machine Seated Row and Machine Standing Calf Raise already carry.
- Trap Bar Deadlift needs `trap-bar` and EZ-Bar Curl needs `ez-bar`. No equipment choice in the app grants either slug, so only a full gym is offered them. A barbell owner gets the routine row's listed substitute.
- Preacher Curl and Skull Crusher require dumbbells, with the barbell optional. The table cannot say "one of these". Their instructions name an EZ-bar or dumbbells, and the barbell and EZ-bar versions are separate rows.
- The three Bulgarian split squats need `flat-bench`, as the dumbbell one does. Barbell Chest-Supported Row needs `adjustable-bench`, as the dumbbell one does.
- Added to the slot list: 930, 942, 947, 1160 (intermediate, like the barbell lunges) and 1162. Left out: 543 and 544 (the list has a version per implement), 1126 (its text describes a machine), 1161 (Smith reverse lunge covers it).
