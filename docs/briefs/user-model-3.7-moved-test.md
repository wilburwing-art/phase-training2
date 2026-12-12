# User model 3.7: a test dropped at check-in moves to a later day

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 3.7. Builder: builder.
Skill to load: `phase-training-planstore-mutation-seams-and-week-caps`.

## Problem

`PlanStore.applyRecovery` (`PhaseTraining/Data/PlanStore.swift`, about line 980)
takes a test off a day whose tested lift's prime mover is now blocked and
serves that day's deload workout (3.6). It stops there. The dropped lift is not
offered on a later deload day that carries it, so sore legs on the squat day
mean no squat test that week. Re-running `TestWeek.apply` as is would test a
lift twice: it starts with an empty tested set, does not skip past days, and
does not skip a day that already serves a test.

## Design

1. `TestWeek.apply` (`PhaseTraining/Data/TestWeek.swift:78`) gains two
   defaulted parameters, placed before `build`:
   - `alreadyTested: Set<Lift> = []` seeds `tested`.
   - `from: Date? = nil`: days whose start of day is before
     `Calendar.current.startOfDay(for: from)` are skipped.
   It also skips any day whose `routineId` is a test routine
   (`TestWeek.lift(forRoutineId:) != nil`); such a day keeps its test. At
   generate no day holds a test yet, so the generate path is unchanged. Update
   the doc comment.
2. `applyRecovery`: record the date of each day whose test it drops (the
   `isServedTest` branch that rebuilds the deload workout). After the loop, if
   any test was dropped, call `TestWeek.apply` on the updated `plan` with
   - `alreadyTested`: the lifts of every day in `plan` that still serves a
     test (`day.routineId.flatMap(TestWeek.lift(forRoutineId:))`), past days
     included;
   - `from: todayStart`;
   - `sessions: sessionStore?.savedSessions ?? []`;
   - a `build` closure that returns nil for a dropped date (the sore day does
     not take a different test the same pass), and otherwise builds
     `TestWeek.workout` with that day's `MuscleRecovery.status(...).blocked`,
     the same as `applyTestWeek` in `PlanStore+Generation.swift:133`. Reuse
     `ctx` from the loop. Extract a shared helper only if it stays small.
   Set `changed = true` when the result differs from the input plan.
3. Nothing else changes: no new persisted fields, no UI.

## Done

- New case in `PhaseTrainingTests/TestWeekPlannerTests.swift`:
  `test_applyRecovery_soreLegsMoveTheSquatTestToTheNextSquatDay`. Use the
  store fixture (`makeStore`, `storeMemory(optIn: true)`). Find the squat test
  day; find the next later lift day whose deload workout (generate with
  `optIn: false` on a second store, as the 3.6 test does) carries a squat. If
  the fixture has none, the test must fail with a message naming that, not
  pass vacuously; if it fails that way, change the fixture (for example
  `liftDaysPerWeek`) until it has one and record that in the report. After the
  sore-legs check-in (soreness dated on the squat day only, as 3.6 does), the
  squat test sits on that later day, the sore day serves no test, and across
  the week each lift is tested at most once.
- Pure `apply` cases: `alreadyTested` blocks a lift; `from` leaves earlier
  days untouched; a day already serving a test keeps it.
- Classes that must pass: `TestWeekPlannerTests`, `SorenessSelectionTests`.

## Slot

Slot A: simulator UDID `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
This builder runs `xcodegen generate` once before building (no new files are
expected, but the project may be stale). Full log to a file, grep it:
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.

Do not commit. Report files changed, classes run with pass counts, decisions
on anything this brief left open, and anything found outside scope.
