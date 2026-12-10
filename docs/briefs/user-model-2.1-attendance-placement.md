# Brief: user model 2.1, attendance placement pass

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.1. Spec: `PLAN-user-model.md` part 6 and Gates.

Skills to load: `phase-training-planner-add-a-rule-pass`, `phase-training-planstore-mutation-seams-and-week-caps`.

Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first xcodebuild. This builder runs `xcodegen generate` (new test file). Do not commit.

## Problem

`Planner.applySkipStreakBias` turns one lift day on a weekday with 3+ misses into rest. It loses a training day and reads only a miss count. `AdherenceModel.weakSlots()` (1.7, gated at 6+ samples and 15+ points under the pooled rate) now says which weekday x length x kind slots this person does not keep. The planner should move an authored lift session off a weak slot onto a free day the person keeps, and keep the lift count.

## Design

### New pass

In `Planner.swift`, replacing `applySkipStreakBias`:

```swift
static func applyAttendancePlacement(plan: WeekPlan,
                                     adherence: AdherenceModel?,
                                     overrides: WeekOverrides?,
                                     defaultMinutes: Int,
                                     today: Date,
                                     calendar: Calendar = .current) -> WeekPlan
```

1. nil `adherence` or empty `weakSlots()`: return `plan` unchanged (strict no-op, `==`).
2. Minutes of a day: `day.durationMinutes ?? day.generatedWorkout?.estimatedMinutes ?? defaultMinutes` (the same order `AdherenceModel` uses for snapshots). Slot of a day: `AdherenceModel.Slot(weekday: Weekday.from(date:calendar:), length: AdherenceModel.bucket(minutes:), kind: .lift)`.
3. Sources: index where `kind == .lift`, `!protected`, `generatedWorkout?.authoredRoutineId != nil`, `startOfDay(date) > startOfDay(today)` (today and past never move: the owner says the user opens the app meaning to train now), and the day's slot is in `weakSlots()`. Order: longest minutes first, then earlier date.
4. Targets: index where `kind == .rest`, `!protected`, `generatedReason == nil` (a rest some rule made, taper, recovery, unavailable, rest reserve, carries a reason and is not free), date after today, weekday not in `overrides?.unavailableDays`. Sport, event and protected days are never a source or a target.
5. Written order stays: a target must lie strictly between the previous and the next lift day (any lift, protected or not) of the week by date, so the session sequence (liftIndex order) the program wrote is unchanged.
6. Event buffers: reject a target with a non-light `.race` event on the next day, a `.hard` race two days on, any `.hard` event the day before, or a `.hard` `.sportSession` the next day (the same windows `applyPreEventTaper`, `applyPostEventRecovery`, `applyPreSportBuffer` enforce). Read `overrides?.events`.
7. Score each remaining target by `adherence.rate(for: targetSlot)` with the source's length bucket. A target qualifies only if its rate is above the source slot's rate and the target slot is not itself weak. Best rate wins; tie, the date nearest the source; tie, the earlier date.
8. Move: the target date gets the source day's content (same `id`, kind, title, routineId, generatedWorkout, sport, liftIndex, notes, durationMinutes, reason) with only `date` changed; the source date becomes `DayPlan(date:, kind: .rest, title: "Rest", generatedReason: ...)`. Never `swapAt` whole `DayPlan`s: dates stay in array order (see "Sibling bug" below). If `generatedWorkout` carries a date, move it too (check `GeneratedWorkout`).
9. Accept a move only if `CNSBudgetEngine.violates(trial)` is false. Otherwise try the next target.
10. Each source moves at most once; a target taken is no longer free. Apply sources in order.
11. Reason text. Moved day: append (with " · " if a reason exists) `"Moved from <Mon>: <weak slot reason>"` using `weekday.short` and the `WeakSlot.reason`. Vacated day: `"Rest. Your <title> session moved to <Tue>, a day you keep more often"`.

### Where it runs

In `Planner.generate`, after the demotion loop and before `scaleForDeload`. It must not run inside the loop: the loop reads any lift that became rest as a demotion and plans the week again with one lift fewer. Replace the `deEmphasizedWeekdays` parameter and its comment with `adherence: AdherenceModel? = nil`. Update the loop comment ("Four passes give a lift day up...") to drop the skip-streak mention and name three passes.

### Caller

`PlanStore+Generation.generate`: delete the `SkipStreakDetector.worstStreakWeekday` call and pass

```swift
AdherenceModel(history: sessionLikelihoodHistory(), travel: overrides.events,
               snapshots: pastPlans, sessions: sessionStore?.savedSessions ?? [],
               defaultMinutes: memory.sessionMinutes, now: today)
```

Pass `defaultMinutes: memory.sessionMinutes` into the pass too (thread it from `generate`'s `memory`). No `planInputsHash` change (adherence must not trigger auto-regen). No `Planner.version` bump.

### Delete

- `Planner.applySkipStreakBias` and the `deEmphasizedWeekdays` parameter.
- `SkipStreakDetector.worstStreakWeekday` (its only app caller goes). Keep `SkipStreakDetector.detect` (Coach and `SessionLikelihoodEngine` read it).
- In `SkipStreakTests`: the three `test_bias_*` cases, `planWithLifts`, `test_worstStreakWeekday_nilWithoutStreak`, and the header comment lines naming them.
- `SportProfileTests.test_skipStreak_rebuildKeepsEveryRole`: rewrite as `test_attendancePlacement_rebuildKeepsEveryRole`: same grid, for each lift weekday of `normal` build an `AdherenceModel` that makes that weekday's lift slot weak, generate with it, `assertRebuildKeepsRoles`, count plans with a "Moved from" reason, assert the lift count equals `normal`'s, and assert moved > 0. If moved is 0 across the grid, report it with why (no authored lifts? no qualifying targets?) instead of loosening.

## Tests

New `PhaseTrainingTests/PlannerAttendancePlacementTests.swift`, direct `WeekPlan` fixtures on a fixed Monday (2026-05-11), plus a fixture helper that builds an `AdherenceModel` with a chosen weak slot from outcomes and missed entries (see `AdherenceModelTests` for how). Cases:

1. nil adherence and an adherence with no weak slot: plan `==` input.
2. Weak long Monday lift, free Tuesday kept well: lift moves to Tuesday, same `id` and `liftIndex`, Monday is rest with the vacated reason, Tuesday carries "Moved from Mon", lift count unchanged, dates still ascending by index.
3. Protected lift, non-authored lift (`authoredRoutineId == nil`), today's lift: none move.
4. Targets refused: a rest with a reason, an unavailable weekday, a past day, a day beyond the next lift (order rule), a day before a hard sport session.
5. A move that would make 3 high-CNS days in a row is refused.
6. Sport days never move and are never targets.
7. Two weak sources: longest goes first and takes the better target.
8. Through `Planner.generate` with a real sport memory (see the skill's "fixture with no sport generates empty lift days"): weak slot on a lift weekday moves the session and keeps the lift count; with `adherence: nil` the plan equals today's output.

## Done

These pass on slot A, one class per run, full log to a file, grepped with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`:
`PlannerAttendancePlacementTests`, `PlannerTests`, `ArcDeloadWeekTests`, `PlannerSupportPatternTests`, `SkipStreakTests`, `SportProfileTests`, `AdherenceModelTests`.

`grep -rn "applySkipStreakBias\|deEmphasizedWeekdays\|worstStreakWeekday" PhaseTraining PhaseTrainingTests` prints nothing.

## Sibling bug (do not fix here)

`CNSBudgetEngine.balance` relocates with `out.days.swapAt(from, to)`, which swaps whole `DayPlan`s with their dates, so the array leaves date order while each day keeps its old date. Filed as a new backlog item by the lead.

## Final report

One message: files changed, each class run with pass/fail counts, decisions on anything this brief left open, anything outside scope.
