# Workout generator 4.30: the wheel's return keeps a later edit to another day

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.30. Built by the lead without a builder.
Built in slot A's DerivedData, run on slots A and B.

## Problem

`switchWorkout` pins a lift that moved off the switched day by itself. The stash held only the dates of those pins, so
the return to the planned stop removed whatever those dates held, including a focus or coach edit made since. The next
rebuild then put the lift back on its old day.

## Changes

| File | Change |
|---|---|
| `DisplacedPlan` | `movedLiftPins: [MovedLiftPin]?` replaces `pinnedLifts: [Date]?`: date, override, kept index, moved reason. No release tag contains the old field. |
| `dropMovedLiftPins` | No pinned day edited: the pins go, as before. A pinned day edited and still booked: every pin stays, the restored day is pinned at rest, and the week is held. |

The restored day needs its own rest pin because the user's edit stops the automatic move from replaying.

## Done

PlannerAttendancePlacementTests, PlanStoreSeamsTests and PlanStoreAutoReshuffleTests pass, plus the backup and
week override classes, because the stash is part of a stored payload.
