# Brief: user model 2.7, an attendance move holds for its week

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.7. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files, no `xcodegen generate`.

Files: `PhaseTraining/Data/WeekPlan.swift`, `PhaseTraining/Data/Planner.swift`, `PhaseTraining/Data/PlanStore+Generation.swift`, `PhaseTrainingTests/PlannerAttendancePlacementTests.swift`.

## Design

1. `WeekPlan.attendanceMoves: [AttendanceMove]?` (from, to, reason). Optional, so saved plans decode. It lives on the plan, so the rollover and erase clear it.
2. `PlanStore.generate` passes the outgoing plan's moves to `Planner.generate(heldMoves:)`. The planner drops any whose dates are outside the week it is building.
3. `applyAttendancePlacement` replays held moves first, in stored order, whatever `today` is and whether or not the slot is still weak. Then the existing pass runs on the other lift days.
4. A replay keeps the landing rules (free rest, between neighbouring lifts, event buffers, CNS budget). When the target day is already past, only a free unprotected rest day is required: sending the session back would put it on an earlier past day. Protected days and saved-workout days are the user's and never replay.
5. A replay that is refused stays recorded, so it returns if the week opens up again. A fresh move from the same source replaces it.

Done: a move made Monday stands on rebuilds on the source day, the target day and the day after, in the planner and through `PlanStore.generate`. Classes: PlannerAttendancePlacementTests, PlannerTests, PlanStoreAutoReshuffleTests; backed-up payload: BackupManagerTests, BackupCoordinatorTests, CloudBackupTests.
