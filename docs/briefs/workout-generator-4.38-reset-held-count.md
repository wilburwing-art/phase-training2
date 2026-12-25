# Workout generator 4.38: a reset day leaves the lift count it had

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.38. Built by the lead without a builder, slots A and B.

## Problem

A focus on a rest day, or a coach rest on a lift, holds the week (`WeekOverrides.hold`) with the edit counted in
`heldDeal.liftCount`. The deal still has the day's dealt kind, so after Reset it fits and the count stays one off. The
rebuild then turns another day into a lift, or a lift into rest.

Recounting the whole week on reset does not work: an event added after the hold moves its lift to another day and
keeps the count, and a pin the wheel wrote after the hold is not in the count either.

## Changes

| File | Change |
|---|---|
| `WeekDeal` | `booked: [Day]?`: the days with a dealt kind that were booked when the deal was held, and what the count has them as. `liftCount(freeing:)` takes the freed ones out, moving only toward the dealt count. Optional, so older payloads load. |
| `WeekOverrides.hold` | Fills `booked`. |
| `Planner.heldDeal` | Returns the deal with that count. It is worked out on every read, so a removed event counts too. |

One side of a drag nets to zero with the other, so resetting it keeps the count, as before.

## Done

PlanStoreSeamsTests, PlannerAttendancePlacementTests and PlanStoreAutoReshuffleTests pass, plus WeekOverridesClearTests,
the backup classes and the planner classes `next.md` requires, because the deal is part of a stored payload.
