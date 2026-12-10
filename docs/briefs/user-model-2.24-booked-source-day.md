# Brief: user model 2.24, editing the day a lift moved off keeps the moved lift

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.24. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files, so no `xcodegen generate`.

Files: `PhaseTraining/Data/PlanStore+EditOverrides.swift`, `PhaseTraining/Data/PlanStore+MissedWorkoutAutopilot.swift`, and tests.

## Cause

A lift that attendance placement or the autopilot moved has no override on its new day: every rebuild deals it to its old day and replays the move. Booking the old day stops the replay, and the held deal has the new day at rest.

## Design

1. `recordKind` and `recordSwap` first find the lifts that left the edited days by themselves (`movedLifts`) and pin each on its new day with its lift index. The day the user is editing is never pinned this way, and neither is a lift already booked.
2. The saved workout, focus and session details still stored on the old day go with the lift. This runs before the edit clears the old day.
3. A lift that left several days (missed twice, or placed and then missed) keeps the others at rest (`restDaysLeft`).
4. A pinned target has no Undo for the automatic move: the next rebuild would reverse it.

The day sheet's day off, sport session, race and travel plan the week again and stay as they are (Phase 0 "Day sheet edits").

Done: PlannerAttendancePlacementTests, PlanStoreAutoReshuffleTests, PlanStoreSeamsTests.
