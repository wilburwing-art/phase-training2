# Workout generator 3.13: editing a row keeps its superset, hold label and warm-ups

Item: docs/PLAN-backlog-2026-12-workout-generator.md 3.13. Built by the lead, slot A.

- `ExerciseTemplate.edited(sets:reps:openedWith:rest:)` copies the row and changes the edited fields. `targetSets`, `targetReps` and `rest` become `var` so the copy also keeps any field added later.
- Reps equal to what the editor opened on: target, band and `repsLabel` stay. New reps: the number is the lifter's own, so the band and `repsLabel` clear. Superset and warm-ups stay either way.
- TodayScreen and DayWorkoutPreviewSheet both call it from `updateExercise`. `repTarget` is removed.

Files: WorkoutTemplate.swift, TodayScreen+TemplateEditor.swift, DayWorkoutPreviewSheet.swift, AuthoredWorkoutTemplateTests.swift, SessionStoreTests.swift. No new Swift file.
Done: AuthoredWorkoutTemplateTests, SessionStoreTests and LoadRuleAgreementTests pass.
