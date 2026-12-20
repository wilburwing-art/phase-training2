# Workout generator 3.12: band rows in the day preview and in saved workouts

Item: docs/PLAN-backlog-2026-12-workout-generator.md 3.12. Built by the lead, slot A.

- `SessionStore.askedReps(for:templateId:)` replaces the static lookup on TodayScreen. The Today tile, the day preview and both library saves read it.
- Day preview: the row line and the editor show the asked reps. The editor passes the reps it opened on, so a sets-only edit keeps the band.
- Library copies store the asked reps as a plain number with no band (`CustomRoutineExercise` has no band field). Each screen builds its copy in a static `libraryCopy(of:store:)` so a test can read it.
- Written rows have no band and save `targetReps` as before.

Files: SessionStore.swift, TodayScreen+TemplateEditor.swift, DayWorkoutPreviewSheet.swift, LoadRuleAgreementTests.swift. No new file, no xcodegen.
Done: LoadRuleAgreementTests, SessionStoreTests and AuthoredWorkoutTemplateTests pass.
