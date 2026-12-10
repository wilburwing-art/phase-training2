# Brief: user model 2.11, dragging a placed lift keeps the weak day at rest

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.11. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files.

Files: `PhaseTraining/Data/PlanStore.swift`, `PhaseTrainingTests/PlannerAttendancePlacementTests.swift`.

## Reproduction

Three sports, three seasons, 2 to 4 lifts, each weekday weak in turn, the placed lift dragged to each later rest day: 15 drags, 2 put a lift back on the weak day. Both are trail running with 3 lifts (off-season and pre-season): Tuesday's lift placed on Wednesday, then dragged to Friday.

## Design

1. `PlanStore.swap` reads the plan's `attendanceMoves`. When either dragged day holds a placed lift, the weak day it left is pinned to rest along with the two dragged days.
2. The pin applies only when the weak day is at rest now, is not one of the dragged days, and holds no user override, event, saved workout or day off.
3. The pin is an ordinary rest override, so the day editor can clear it.

Done: a `PlannerAttendancePlacementTests` store case that places, drags, and finds the weak day at rest with the lift and sport counts unchanged; it fails before the change. Classes: PlannerAttendancePlacementTests, PlannerTests.
