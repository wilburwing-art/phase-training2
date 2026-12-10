# user-model 2.22: a shortened lift gets a shorter workout

Built by the lead. Files: `WorkoutGenerator.swift`, `Planner.swift`,
`PlanStore.swift`, `PlanStore+EditOverrides.swift`, `PlanStore+Generation.swift`,
`PlanStore+LLMRefinement.swift`, `PlanStoreSeamsTests`. Slot A. No new Swift
file, so no `xcodegen generate`.

- `WorkoutGenerator.generateLift(dayMinutes:)` fits a session the way the
  check-in time chip does. With both set, the smaller one counts. The
  `timeBudgetMinutes` stamp stays the chip's alone, because `applyRecovery`
  compares it with the check-in.
- `Planner.rebuildLift` builds one day of a built week with the planner's own
  arguments: lift index, lift count, week tone, sport neighbours, deload cut.
- `PlanStore.fit` runs after `applyDetails` in `generate`, and in
  `applyAccepted` on each lift whose minutes the edit changed.
- `fit` first rebuilds the day at its old length. When that gives the workout
  the day holds, it rebuilds at the new length. Otherwise something else shaped
  the session (a user or coach edit, a travel day, support-sport lightening), so
  it cuts trailing rows from the workout the day holds and keeps the rest.
- Saved-workout and picked-routine days are left alone.
- `applyRecovery`, the LLM refinement and `composeWorkout(for:)` pass the day's
  minutes, or they would build it at full length again.

Done: the new cases fail before the change; PlanStoreSeamsTests and
PlanStoreAutoReshuffleTests pass, plus SorenessSelectionTests and
AuthoredRoutineTests (the time chip's own classes).
