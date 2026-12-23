# Workout generator 4.16: name only the sore muscles a workout trains

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.16. Built by the lead without a builder. Slot A runs
`SorenessSelectionTests`, slot B runs `SlotServingTests`. No new Swift file, so no `xcodegen generate`.

## Design

- `GeneratedWorkout.soreAreas` stays the stamp `PlanStore.applyRecovery` compares. Its three writers do not change.
- `GeneratedWorkout.easedCaption` (new, `Data/WeekPlan.swift`) names the sore areas that a row has as a primary
  muscle, in stamp order, and is nil when there are none. It is computed from the rows when shown, so saved plans
  are fixed too and a movement the lifter swaps in or out counts.
- `TodayScreen.insightCopy` shows it, and falls through to the protected and shortened captions when it is nil.

## Done

`SorenessSelectionTests`: an upper body day with sore quads has no caption and a leg day names quads, on a generated,
a written and an engine day. `SorenessSelectionTests` and `SlotServingTests` pass.
`SorenessEasesTodayUITests` seeds one lift day (`--seed-one-lift-day`), which rebuilds as a ski day with quads on any
date, and passes in a UI run. The old seven-lift seed rebuilt today as Upper push.
