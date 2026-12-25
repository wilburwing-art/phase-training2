# 4.39 The wheel's return off a sport day, and after a focus

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.39.

## Defect
- `recordSwap` marks the stash (`DisplacedPlan.dragPinOnTop`) only when the stop
  is a rest day, and the stash holds no sport. A saved workout dragged off a
  sport day leaves its `.lift` pin, and the restored day has kind sport and no sport.
- `recordFocus` pins the wheel's day as a lift and marks nothing, so a rest or
  sport stop turns into a lift on the next rebuild.

## Design
- `DisplacedPlan.sportSlug` (optional, so older payloads load) keeps the sport.
  The return puts it back on the day.
- The mark covers a sport stop too, and a focus sets it when no lift pin was
  there before. A pin that was there is the moved lift's own, on its missed day.
- The return pins a marked rest stop at rest and a marked sport stop as that sport,
  then holds or re-deals the week as 4.34 does.
- An event or a day off that stays behind outranks what its day gets in the drag.
  `moveSavedOffABookedDay` then moves only the saved workout, as a wheel pick does.
- A focus marks the stash only when the date holds a saved workout. A cleared day
  can still hold an old stash (4.47).

## Files
`PlanStore+EditOverrides.swift`, `PlanStore+TodayWorkoutSwitch.swift`,
`WeekOverrides.swift`, the three test classes, `docs/schema/`.

## Done
PlanStoreSeamsTests, PlanStoreAutoReshuffleTests, PlannerAttendancePlacementTests,
the planner classes and the backup classes from next.md. Slots A and B, no `xcodegen`.
