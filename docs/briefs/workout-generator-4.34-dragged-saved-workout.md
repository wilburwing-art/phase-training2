# 4.34 The wheel's return after a saved workout was dragged

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.34.

## Defect
`recordSwap` moves the saved workout's stash with it and pins the target `.lift`.
The planned stop then restores the stash (rest) on the target and leaves the
`.lift` pin, so the next rebuild deals a lift there. A saved workout tried on
any rest day and dragged does the same.

## Design
- Leave the drag's `.lift` pin. A `.rest` pin there would hide a missed saved
  workout from `MissedWorkoutAutopilot`, which reads `.rest` as a planned skip.
- `recordSwap` sets `DisplacedPlan.dragPinOnTop` when the stop under the moved
  saved workout is a rest day. `PlanStore.generate` turns it false when it deals
  the week anew, because that deal counts the pin in its lift target.
- On the return, in `dropMovedLiftPins`: pin the restored day at rest. Hold the
  week again when the pin was on top, else blank the deal's profile hash, so the next
  rebuild, or an edit before it, deals the week to its target.
- A missed lift that moved by itself can keep the user's own `.lift` pin on the
  missed day. No drag wrote it, so it stays when the move replays. When the
  new-day pins are kept the move does not replay, and the missed day is pinned
  at rest.

## Files
`PhaseTraining/Data/PlanStore+EditOverrides.swift` and the three test classes.

## Done
PlannerAttendancePlacementTests, PlanStoreSeamsTests, PlanStoreAutoReshuffleTests,
plus the planner classes from next.md (GeneratorCompositionTests,
RecoveryWeekProbeTests, SeasonTimelineTests). Slots A and B, no `xcodegen`.
