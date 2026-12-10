# Brief: user model 2.14, a drag changes only the days it names

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.14. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files.

Files: `Planner.swift`, `WeekPlan.swift`, `WeekOverrides.swift`, `PlanStore.swift` under `PhaseTraining/Data/`, `PhaseTrainingTests/PlanStoreSeamsTests.swift`.

## Cause

`Planner.generateUnbiased` deals the shape's kinds over whichever days no override holds. A drag pins two days, so the same queue falls on different days.

## Design

1. The planner records its deal on the plan (`WeekPlan.deal`): the kind given to each unbooked day before the later passes, the days the arc deload, CNS budget or rest reserve gave up, the lift target, whether it was a deload, and the hash of the profile inputs.
2. `PlanStore.swap` copies the deal to `WeekOverrides.heldDeal` (Optional, so old payloads decode) with the lift count the dragged week should have.
3. The planner reuses a held deal when the profile hash and the deload answer match and every unbooked day has a kind in it. Otherwise it deals again: an edit that frees a day (reset, removed event, day back on) has no kind for that day.
4. The kinds recorded are the ones before support days, tapers, saved workouts and replayed moves, because those passes run again on each build. A CNS relocation is recorded where it landed.
5. "Re-plan week" drops the held deal.
6. A secondary sport's promoted day that the user dragged counts as booked, or the promotion would add a second one.

The safety passes still win: a drag that makes three hard days in a row, or lands a lift beside a race, can still change another day.

Done: PlanStoreSeamsTests, PlannerAttendancePlacementTests, PlannerTests, SessionMixTests, plus PlanStoreAutoReshuffleTests, CNSBudgetTests, ArcDeloadWeekTests, SportProfileTests, and BackupManagerTests, BackupCoordinatorTests, CloudBackupTests for the new stored fields.
