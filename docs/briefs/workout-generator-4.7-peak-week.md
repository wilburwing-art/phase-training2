# Workout generator 4.7: one peak countdown for the whole week

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.7. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

`Planner.generate` sets `planClock` to its `today` for all seven days; `Planner.rebuildLift` and `applyTestWeek` set it
to `day.date`. With the peak 18 days after Monday the week was built at 18 days (arc deload) and its Saturday rebuilt at
13 (`deloadNextWeek`), so the rebuild stopped ranking last week's movements first. Confirmed as a served change: with
last week's ids in `recentlyPicked`, an alpine skier's rebuilt Saturday held 329, 931, 13, 227, 242 where the same
rebuild with the peak 40 days out held 329, 13, 227, 242, 636.

## Changes

| File | Change |
|---|---|
| `SportSeasonGenerator.cycleStatus` | Counts from `(planClock ?? Date()).startOfTrainingWeek()`. |
| `ArcDeloadWeekTests` | The 4.6 case on fixed dates, every weekday, midnight and evening clocks. New case: one `cycleStatus` for each lift day, and the rebuild matches a far-peak rebuild. |

`Planner.version` stays at 4: a saved week keeps its answer until a day in it is rebuilt.

Out of scope, both found here: the week counter that ticks mid-week (4.8), and the sport-day lightening that build and
rebuild disagree on (4.9).
