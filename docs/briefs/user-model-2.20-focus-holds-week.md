# Brief: user model 2.20, picking a focus changes only that day

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.20. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files, so no `xcodegen generate`.

Files: `PhaseTraining/Data/PlanStore+EditOverrides.swift`, `PhaseTraining/Screens/WeekDayEditSheet.swift`, and tests.

## Cause

`WeekDayEditSheet.setLiftFocus` pins one day without `WeekOverrides.hold`, so the planner deals the shape again over the other six.

## Design

1. `PlanStore.setLiftFocus(_:on:memory:today:)` takes the sheet's write, then calls `hold(plan)`, as `swap` does.
2. A lift that attendance placement or the autopilot moved leaves its old day at rest (`restDaysLeft`), because the pin stops the move from replaying. Its saved workout and session details come to the pinned date.
3. A rest day ("Add lift workout") goes through `recordKind(.lift)`, the same path as an accepted coach edit.

Done: PlanStoreSeamsTests (a focus on every lift, and a lift added on every rest day, leaves the other days' kinds), PlanStoreAutoReshuffleTests, PlannerAttendancePlacementTests, WeekOverridesClearTests.
