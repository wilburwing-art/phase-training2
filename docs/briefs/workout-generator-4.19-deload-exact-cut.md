# Workout generator 4.19: a deload day is last week's exact cut

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.19. Built by the lead without a builder.
Built once in slot B (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-B`), run on slots A and B.

## Problem

`SlotWeek` balances a deload week from the templates' sets. A slot refilled with another movement moves the
ceilings, so the balance can settle on other sets than last week's. Generated deload days in `SlotSweepTests`
whose movements, order or 0.7 set cut differ from last week's:

| Sweep | Before | After |
|---|---|---|
| Climbing | 3 | 0 |
| Skiing | 5 | 0 |
| Mountaineering | 20 | 0 |
| Climbing, injured | 6 | 0 |
| Skiing, injured | 8 | 0 |
| Mountaineering, injured | 65 | 0 |
| No sport, both sweeps | 0 | 0 |

## Change

- `GeneratorContext.weekBeforeLiftSets` carries last week's sets beside `weekBeforeLiftIds`.
- `SlotWeek.build(setsBefore:)`: a deload day holding exactly last week's movements takes last week's sets, and no
  balancing step moves them. Optional rows last week did not have are left out first. Other days are balanced around it.
- `SlotServing.settledWeek`: if such a week fails the weekly sets or push to pull check, because this week's written
  days differ, it is balanced afresh once.
- `GeneratedExercise.uncutSets`: the sets of a row before the day's own cut, nil when nothing was cut. The next deload
  starts from it. An "adjust" of the sets by the user or coach clears it.

## Decision

The item's default was the template's sets for rows already cut last week. The saved plan marks low energy, soreness
and the arc deload, and has no mark for low readiness, so those rows could not be found. Recording the sets covers
every cut and keeps what the week's balance had settled on.

## Tests

`SlotSweepTests` "deload cut" check on week 4, `SlotServingTests.test_deload_afterADayAlreadyCut_isCutFromItsFullSets`,
and cases in `PlanHistoryTests`, `SlotReasonTests`, `SessionStoreTests` and `WorkoutDiffBuilderTests`.
