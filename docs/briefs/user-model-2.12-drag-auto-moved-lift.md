# Brief: user model 2.12, dragging an auto-moved lift keeps the missed day at rest

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.12. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files.

Files: `PhaseTraining/Data/PlanStore.swift`, `PhaseTrainingTests/PlanStoreAutoReshuffleTests.swift`.

## Design

1. `PlanStore.swap` finds the automatic moves whose moved day (`auto.movedDayId`) is one of the two dragged days, and pins each missed date to rest. A lift moved twice carries one id, so both missed dates are pinned.
2. The weak-day pin from 2.11 also looks back from those missed dates, for a lift placement moved first and the user then missed.
3. The pin applies only when the missed day is at rest now and is not a dragged day. It replaces a lift the user had pinned there (that lift is the one that moved). Any other override, event, saved workout or day off stays.

Done: `PlanStoreAutoReshuffleTests` cases that miss, auto-move and drag find the missed day at rest and the lift on the dragged day, with the same number of lifts ahead; they fail before the change. Classes: PlanStoreAutoReshuffleTests, PlannerTests, PlannerAttendancePlacementTests, PlanStoreSeamsTests.
