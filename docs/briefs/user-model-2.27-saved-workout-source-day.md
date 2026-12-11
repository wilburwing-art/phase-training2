# Brief: user model 2.27, a saved workout on the day a lift moved off keeps the moved lift

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.27. Slots A and B. Built by the lead; no new Swift files.

Files: `PhaseTraining/Data/PlanStore+EditOverrides.swift`, `PhaseTraining/Data/PlanStore+TodayWorkoutSwitch.swift`, `PhaseTraining/Data/WeekOverrides.swift` (`DisplacedPlan.pinnedLifts`), `PhaseTraining/Screens/OverrideTodaySheet.swift`, `PhaseTraining/Screens/TodayScreen+TemplateEditor.swift`, and tests.

## Cause

Three writers put a saved workout on a day through `customRoutineByDate` directly, so 2.24's pin never ran. A saved workout turns its day into a lift. `Planner.applyAttendancePlacement` then refuses to replay a move off that day, and `replayAutoMoves` reads a saved workout on the missed day as the moved lift's own and carries it to the target. Either way the moved lift is gone after the next rebuild.

## Design

1. `PlanStore.keepMovedLifts(off:to:)` runs 2.24's `pinMovedLifts` for one day and returns the dates whose pin changed.
2. `PlanStore.scheduleSavedWorkout` (the schedule sheet and the template editor's save) pins, then writes the saved workout, inside one `updateOverrides`.
3. Today's wheel (`switchWorkout`, saved and sample stops) pins the first time it displaces a day and keeps those dates on `DisplacedPlan.pinnedLifts` (Optional, so old payloads decode). The planned stop drops those pins, so the week goes back to what it was.

Done: PlannerAttendancePlacementTests, PlanStoreAutoReshuffleTests, PlanStoreSeamsTests.
