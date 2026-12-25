# Workout generator 4.33: no extra lift after the wheel's return

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.33. Built by the lead without a builder.
Built in slot A's DerivedData, run on slots A and B.

## Problem

A lift moved from Monday to Thursday by itself. The wheel puts a saved workout on Monday and pins Thursday. An edit to
another day calls `WeekOverrides.hold`, which counts Thursday's pin and Monday's dealt lift. The return dropped the pin
and left the held count one too high.

Holding again after dropping the pin does not work: once the week was rebuilt, `plan.deal` has no kind for Thursday, so
the week would be dealt anew. Recounting on every return does not work either: a deal held before the wheel is right as
it is, and 4.32 needs its overrides back untouched.

## Changes

| File | Change |
|---|---|
| `DisplacedPlan` | `heldWithPins: Bool?`. Optional, so older stashes load. |
| `WeekOverrides.hold` | Sets it on a stash whose lift pin has a kind in `plan.deal`, so the deal was made before the pin. |
| `dropMovedLiftPins` | With it set, keeps the pins, rests the restored day and holds the week, as 4.30 does for an edited pin. |
| `PlanStore.generate` | Clears it when the planner ignores the held deal (profile or deload change, day reset, re-plan). The week is then dealt with the pin in its target (review rounds 1 and 2). |

The cost is 4.30's: a pinned move has no Undo on Week.

## Done

PlannerAttendancePlacementTests, PlanStoreSeamsTests and PlanStoreAutoReshuffleTests pass, plus the backup classes and
the planner classes `next.md` requires, because the stash is part of a stored payload.
