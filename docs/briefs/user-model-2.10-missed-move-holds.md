# Brief: user model 2.10, an automatic missed-lift move holds for its week

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.10. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files, no `xcodegen generate`.

Files: `PhaseTraining/Data/Planner.swift`, `PhaseTraining/Data/PlanStore+Generation.swift`, `PhaseTraining/Data/PlanStore+MissedWorkoutAutopilot.swift`, `PhaseTrainingTests/PlanStoreAutoReshuffleTests.swift`.

## Design

1. The miss log already holds the move (from, to, moved day id, undone or not), so nothing new is saved. `PlanStore.generate` replays it after the planner, the attendance moves and the saved workouts.
2. Entries replay in the order they were logged, then by missed date, so a lift moved twice ends on its second target.
3. The replayed day takes the entry's `movedDayId`. `autoMoves` and undo find the day by that id.
4. A replay needs a lift on the missed date and an unprotected rest day on the target that is not marked off. A target today or later also stays out of the race, hard-event and peak tapers. Anything the user put on the target wins.
5. An undone entry does not replay.

Done: a new `PlanStoreAutoReshuffleTests` case moves a lift, rebuilds, and finds it on the target with undo available; it fails before the change. Classes: PlanStoreAutoReshuffleTests, PlanStoreMissedWorkoutTests, PlannerTests, PlannerAttendancePlacementTests, BackupManagerTests.
