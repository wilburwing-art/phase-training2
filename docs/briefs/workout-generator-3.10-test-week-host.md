# Brief: workout generator 3.10, test weeks host a logged lift

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.10.
Skill: `phase-training-season-generator-engine-pitfalls`.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/TestWeek.swift` (`loggedLifts`, `suits`, a third pass in `apply`)
- `PhaseTrainingTests/TestWeekPlannerTests.swift` (ten new cases)

No new Swift file.

## Design

`TestWeek.apply` keeps its two passes: the main lift a day serves, then a barbell front
squat day. A third pass follows. For each main lift the person logged in the last block and
no day has tested (squat, deadlift, bench, overhead press, in that order), a lift day with no
main lift hosts the test. The same build closure runs, so the injury, equipment and soreness
filters decide as before, and a build without the lift moves on to the next host.

- Last block: the three build weeks before the week (`PlanArc.buildWeeksBeforeDeload`). Four
  weeks would reach the previous test week, and one test would keep the lift coming back.
- Logged: a done strength set with weight on an exercise a test uses, matched by coach.db id
  through aliases. Name matching alone counts Cossack squats as squats.
- Host order: days the generator built before written sport days, then a focus that suits the
  lift, then date. At most one written day gives way per pass, because sport days are served
  as written.
- Pinned days, saved-workout days and days with no exercises never host.

`PlanStore.applyRecovery` calls `apply` too, so a hosted test dropped for soreness gets its
own workout back and the lift can move to a later free day.

## Measured

Off-season, full gym, `phaseStartedAt` 0 to 31 weeks back, test weeks with a squat test. Three
logged back squat sessions, before and after:

| Sport, lift days | Before | After |
|---|---|---|
| Swimming, 4 | 0 | 32 |
| Surfing, 4 | 16 | 32 |
| General fitness, 4 | 0 | 32 |
| Ski mountaineering, 4 | 30 | 32 |
| Ski mountaineering, 3 | 27 | 27 |
| Alpine skiing, climbing, cycling, running, soccer, 4 | 32 | 32 |

Day hiking at 4 days reads 0 with no history and 32 with it. With no squat logged, every other
row keeps its "before" count. Ski mountaineering at 3 days has five weeks where each lift day
already carries another main lift, so no day is free to host.

## Done

`TestWeekPlannerTests` passes, plus the classes that read test weeks.
Slot A `-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
