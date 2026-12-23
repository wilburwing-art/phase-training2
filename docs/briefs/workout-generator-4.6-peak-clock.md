# Workout generator 4.6: days to the peak read the plan's clock

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.6. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

`SportSeasonGenerator.cycleStatus` counted days to `targetObjectiveDate` from `Date()`. The phase and week number on the
same `AthleteState` come from `planClock`, so a staged week could take the arc's deload while its own dates sit inside
the 14 days where the peak overrides the arc.

## Changes

| File | Change |
|---|---|
| `AthleteState` | `planClock: Date?`, nil for now, set from `memory.planClock` in `from`. |
| `SportSeasonGenerator.cycleStatus` | Counts from `athlete.planClock ?? Date()`. |
| `ArcDeloadWeekTests` | Peak 16 days out: nil clock gives `deload`, a clock 7 days ahead gives `deloadNextWeek`. |
| `SeasonInvariantTests` week sweep | `now` is 2026-11-09. |

Out of scope: a day rebuilt later in its own week counts from that day (4.7).

## Done

The three classes named in 4.6 pass, plus the classes that set a peak date or read the arc: `MesocycleProgressionTests`,
`PlannerTaperPromotionTests`, `PlannerTests`, `ProfileFieldCoverageTests`, `RecoveryWeekProbeTests`, `SportProfileTests`,
`GeneratorWeekInvariantTests`.
