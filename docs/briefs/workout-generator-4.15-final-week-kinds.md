# Workout generator 4.15: lifts are built against the final kinds of the week

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.15. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

`Planner.generateUnbiased` built each lift from the dealt kinds. The passes after it add a second sport's day
(`applySecondarySportPromotion`) or turn a sport day into rest or an event (`applyPreEventTaper`,
`applyPostEventRecovery`, `applyPeakDateTaper`). `Planner.rebuildLift` reads the finished week, so the two disagreed on
which lifts sit beside a sport day. `makeOverrideSlot` passed no `adjacentSportDay` at all.

## Change

- Before any lift is built, the passes run on a draft of the week that holds only the kinds. `isNextToSport` reads the
  sport days of that draft.
- The taper, recovery, buffer and peak passes moved into `applyTaperAndRecovery`, called on the draft and on the built week.
- `makeOverrideSlot` takes `adjacentSportDay`. A routine the user picked returns before it is read.
- `applySupportPattern` is left out of the draft: it lightens the lifts beside its own days.

`Planner.version` stays at 4, as in 4.9: a saved week keeps its answer until a day in it is rebuilt.

## Done

Four `PlannerTests` cases, one per week: alpine skiing, climbing, swimming and trail running at 2 to 4 lift days, in
season and event prep (peak week: event prep only, peak on each day of the week). Assertion failures before the change:
second sport 4, day set to lift 15, hard race 3, peak date 3. None after.
The 4.9 full grid counts (18, 42, 36, 18) were not measured again; the cases cover a part of that grid.
