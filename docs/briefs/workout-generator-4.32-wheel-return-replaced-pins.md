# Workout generator 4.32: the wheel's return puts back a focus it replaced

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.32. Built by the lead without a builder.
Built in slot A's DerivedData, run on slots A and B.

## Problem

The order in the item (focus set on Tuesday after the first move, wheel on Monday) does not lose the focus: the focus
rebuilds the week, the lift gets a new id, and the wheel on Monday writes no pin. The other order does. A focus set on
Monday, a lift missed on Monday and Tuesday, and the wheel on Tuesday: `settle` rests Monday over its focus pin, and the
return removed that rest pin and the lift's pin.

## Changes

| File | Change |
|---|---|
| `DisplacedPlan` | `replacedPins: [MovedLiftPin]?`, what each pinned day held before. Optional, so older stashes load. |
| `displace` | Fills it from the overrides before `keepMovedLifts`. |
| `dropMovedLiftPins` | Puts it back on each day whose pin is unchanged. An edited day is left alone, as in 4.30. |

## Done

PlanStoreAutoReshuffleTests, PlannerAttendancePlacementTests and PlanStoreSeamsTests pass, plus the backup and week
override classes, because the stash is part of a stored payload.
