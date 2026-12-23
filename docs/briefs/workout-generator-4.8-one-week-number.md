# Workout generator 4.8: one week number for the whole week

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.8. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

`TrainingMemory.weeksInCurrentPhase` read the phase at the week start and counted days to `planClock` itself. A phase
begun on a Wednesday therefore changed its number on Wednesday. `Planner.generate` puts `planClock` on its `today`,
`Planner.rebuildLift` on `day.date`, so a rebuild seeded another session. Confirmed by the new case before the fix: 6 of
the rebuilt engine days differed, for example climbing Thursday (975 in place of 132) and alpine skiing Friday (1202 in
place of 226).

## Decision: move the shared property

Readers checked: the generator, `represcribe`, `SlotServing`, `AuthoredRoutine`, the Today caption ("Week N"), the day
preview, the widget and the watch. The last four use the number to show an authored routine's reps for the week the
generator served, so they need the generator's number. All of them now read one count.

The count is whole days from the start of the phase's first day to the Monday of the clock's week, by sevens.

- A week built on its Monday keeps the number it had. One exception: a phase stamped on a Monday afternoon is now a full
  week old at midnight the next Monday, where the old count waited for the hour.
- A phase begun mid-week stays in week 1 through the end of the next week, as a Monday build already had it.
- "Week N" on Today changes on Monday, never mid-week.

## Changes

| File | Change |
|---|---|
| `TrainingMemory.weeksInCurrentPhase` | Counts to `(planClock ?? Date()).startOfTrainingWeek()`. |
| `ArcDeloadWeekTests` | New case: three sports, phase begun on a Wednesday one to three weeks back, one number on all seven days and the same exercises on rebuild. The phase week 4 case uses fixed dates. |
| `SeasonPhaseTimelineTests` | Counter cases use a fixed Monday, since "7 days ago is week 2" no longer holds on every weekday. New cases: week-start count, same answer all week, no clock. |

`Planner.version` stays at 4: a saved week keeps its answer until a day in it is rebuilt.

Out of scope: the sport-day lightening that build and rebuild disagree on (4.9).
