# Workout generator 4.9: build and rebuild agree on the sport day next door

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.9. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

`Planner.generateUnbiased` places queued days in date order, and `isNextToSport` read only placed slots. A lift the day
before a queued sport day was built as if no sport followed. `Planner.rebuildLift` reads the finished week and lightened
it. A workout the user moved is built before the whole queue, so it missed queued sport days on both sides.

## Change

`isNextToSport` also reads the dealt kinds in `pendingKinds`. Nothing else moves: `lighten` still applies only to the
season engine's sport sessions in phases whose `PhaseRule.deferToSport` is set. Written routines and complement days
do not read the flag.

`Planner.version` stays at 4: a saved week keeps its answer until a day in it is rebuilt.

## Measured

`GeneratorWeekInvariantTests.weekGrid` weeks in the phases that defer to the sport, before and after: 77 of 27,405 grid
days changed, all in the snow sports (event prep at 2 and 6 lift days, maintenance at 6). Each changed day is now marked
lightened. 63 of them lose one or two movements, 13 keep the count and change a movement or its sets, and one changes
only its label. The other phases cannot change, because the flag is read only where `deferToSport` is set.

Built against rebuilt, same phases, full gym, 2 to 4 lift days, after the change (lift days whose lightening differs):

| Week | Differ | Lift days |
|---|---|---|
| Plain | 0 | 2,319 |
| Second sport in season (`applySecondarySportPromotion` adds the sport day after the lifts are built) | 18 | 2,175 |
| Day set to lift by the user (`makeOverrideSlot` passes no adjacency) | 42 | 7,359 |
| Hard race in the week | 36 | 9,582 |
| Peak date in the week | 18 | 3,423 |

The last four are backlog 4.15.

## Done

`PlannerTests.test_liftBeforeAQueuedSportDay_isLightenedAtBuildAndRebuild`: four sports, in season and event prep, 2 to 4
lift days, queued and moved lifts. 17 failures before the change, none after.
