# Brief: user model 3.2 Test week in the planner

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 3.2 (read its full text). Spec: `PLAN-user-model.md`.
Agent: builder-heavy. Skills to load: `phase-training-periodization-model-no-auto-deload`, `phase-training-trainingmemory-field-needs-probe`, `phase-training-authored-routine-serving`.

## State today (measured 2026-12-11)

- 3.1 shipped routines 580 to 584 in coach.db: `test-week-squat` (exercise 57 Barbell Back Squat), `test-week-deadlift` (59 Conventional Deadlift), `test-week-trap-bar-deadlift` (451 Trap Bar Deadlift), `test-week-bench` (900 Barbell Bench Press), `test-week-overhead-press` (904 Barbell Overhead Press (Strict)). Confirm the exact slugs in `db/source/routines.json`. Each is one row, 2 x 3 at RPE 8-9; the ramp is in the row's note.
- `ArcDeloadChoice` (`PhaseTraining/Data/WeekOverrides.swift:155`): `applied`, `declined`. Raw-string Codable.
- `PlanArc.resolve(choice:tone:) -> ArcWeek` (`PhaseTraining/Data/PlanArc.swift:50`). `ArcWeek { deloadWeek, startsCooldown }`.
- `PlanStore.generate` (`PhaseTraining/Data/PlanStore+Generation.swift:43`) stores `.applied` on the first generate of a week when `planArcSignal == .deload`, then calls `Planner.generate(... deloadWeek: arc.deloadWeek ...)`, then `applyCustomRoutineOverrides`, `replayAutoMoves`, `applyDetails`, `fit`.
- `AuthoredRoutine.workout(forRoutineId:memory:context:focus:profile:...)` (`PhaseTraining/Data/AuthoredRoutine.swift:408`) sets no `warmUpSets` and appends `WorkoutGenerator.progressiveOverloadHint` to each row's note (`:451`).
- `WarmUpSet.standardRamp` lives at `PhaseTraining/Data/WeekPlan.swift:196`.
- Main-lift name matching already exists: `StrengthRateFit.mainLift(named:)` over `StrengthStandards.CanonicalLift` `.bench .squat .deadlift .ohp` with fragments and disqualifiers (Romanian, front, dumbbell bench, seated OHP are excluded).

## Design

1. `TrainingMemory.testWeeksOptIn: Bool`, decode default false (match the decoder's existing `try? ... ?? default` style, `TrainingMemory.swift:205`), encoded. Probe in `ProfileFieldCoverageTests`: skip both seams, skipReason along the lines of "read only when the arc fires; the week's stored arcDeload choice carries the decision, so toggling it must not regen the week". Do not add it to `planInputsHash` or `CoachContext.snapshot`.

2. `ArcDeloadChoice.testWeek` (raw "testWeek"). Comment: the arc fired and the opted-in lifter's main-lift days serve the test routines; the rest of the week is the deload.

3. `ArcWeek` gains `testWeek: Bool`. `PlanArc.resolve`: treat `.testWeek` like `.applied` for `deloadWeek` and `startsCooldown`, and `testWeek = (choice == .testWeek && deloadWeek)`. So Recovery tone and Build tone serve no test (Recovery: the lifter asked for a light week; Build: the arc stands down). Keep every existing call compiling (`ArcWeek(deloadWeek:startsCooldown:)` sites: give `testWeek` a default of false or update them).

4. `PlanStore.generate`: when `overrides.arcDeload == nil` and the signal is `.deload`, store `.testWeek` if `memory.testWeeksOptIn`, else `.applied`. `isArcDeloadWeek` stays `resolve(...).deloadWeek` (a test week is still labelled DELOAD). A stored choice is never re-evaluated, so turning the opt-in on mid-week changes nothing for that week (3.3 adds the explicit choice).

5. New `PhaseTraining/Data/TestWeek.swift`, `enum TestWeek`:
   - `static let routineSlugs: [StrengthStandards.CanonicalLift: String]` for squat, bench, ohp; deadlift resolves via `deadliftSlug(...)`.
   - `static func lift(in workout: GeneratedWorkout, excluding: Set<CanonicalLift>) -> (lift, exerciseName)?`: the first exercise, in workout order, whose name `StrengthRateFit.mainLift(named:)` maps to an untested lift.
   - `static func deadliftSlug(dayExerciseName: String, sessions: [SavedSession]) -> String`: the variation the user logs. Walk saved sessions newest first; the first logged exercise whose name maps to `.deadlift` decides: name contains "trap" or "hex" → trap bar, else conventional. No deadlift logged: the day's own exercise name decides the same way.
   - `static func apply(to plan: WeekPlan, overrides: WeekOverrides, sessions: [SavedSession], build: (routineId: Int, day: DayPlan) -> GeneratedWorkout?) -> WeekPlan`: walk days in date order. Eligible: `kind == .lift`, has a `generatedWorkout`, and the date carries no user pin (no `DayKindOverride.lift(routineId:)` with a non-nil routineId and no `customRoutineByDate` entry; use the existing `overrides` accessors). For each eligible day, find its first untested main lift; resolve the routine id from the slug through `CoachDatabase` (find the lookup the code already uses for slugs; add one only if none exists); `build` it; on a non-nil workout replace `generatedWorkout`, `routineId`, and the day's title with the routine name, and mark that lift tested. Each lift is tested at most once in the week. A day with no untested main lift, or whose build returns nil (injury or equipment filter emptied it), keeps its deload workout.
   Keep `apply` pure (the closure injects the coach.db build) so tests can drive it with hand-built plans.

6. `AuthoredRoutine.workout` gains `loadTargets: Bool = true`. False skips the `progressiveOverloadHint` append. `TestWeek` builds with `loadTargets: false`, then sets `warmUpSets = WarmUpSet.standardRamp` on the first exercise. Comment why: the hint maps the best set to 3 reps and steps it up 2.5% (225x5 reads about 245x3, past the estimated 3RM), against an RPE 8-9 top set.

7. Wire it in `PlanStore.generate` right after `Planner.generate` and before `applyCustomRoutineOverrides`, only when `arc.testWeek`. The build closure calls `AuthoredRoutine.workout(forRoutineId:memory:context:focus:profile:loadTargets: false)` with the same profile and focus arguments other authored-day call sites pass (find one with grep and copy its profile construction).

## Out of scope

Profile toggle and the "Test week" button on the notice (3.3). Test results and calibration (3.4). No change to `planInputsHash`.

## Done

- New `PhaseTrainingTests/TestWeekPlannerTests.swift`. Cases, at least:
  - resolve: `.testWeek` with nil/typical/busy → deload, cooldown, testWeek; with recovery → no testWeek, cooldown; with build → none.
  - `apply` on a hand-built plan: squat+bench day and a deadlift day and an OHP day → each served its test routine once; a second squat day keeps its workout; a Romanian-deadlift-only day keeps its workout; a pinned day keeps its workout; build returning nil keeps the workout.
  - `deadliftSlug`: trap bar logged most recently → trap bar slug; conventional logged most recently → conventional; nothing logged + day "Trap Bar Deadlift" → trap bar.
  - built test workout (real coach.db, full gym memory): first exercise has `standardRamp` warm-ups, no exercise note contains the load-target hint text (use the hint's real marker string; read `progressiveOverloadHint` for it) even when the memory/context carries a prior best for that lift.
  - store-level, through the real arc signal (copy the `ArcDeloadWeekTests` fixture): opted-in → stored `arcDeload == .testWeek`, `isArcDeloadWeek` true; not opted-in → `.applied` and no day carries a `test-week-` routine. For the opted-in store case assert that every day whose routine is a test-week routine is a lift day and that no lift is served twice; if the fixture's generated lift days contain a main lift, also assert at least one test day (pick a memory whose generated lift days do contain one; say which in the report).
  - `TrainingMemory` decodes an old payload without the key as `testWeeksOptIn == false`.
- `ArcDeloadWeekTests`, `PlanArcTests`, `TestWeekPlannerTests`, `ProfileFieldCoverageTests` all pass.

## Slot

Slot A: iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first xcodebuild. Every call passes `-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2'`. One class per run, full log to a file, grep it with `grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.

This builder runs `xcodegen generate` (two new Swift files). Do not commit.
