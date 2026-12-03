# Brief: showcase 2.1, showcase stop model and session builder

Backlog item: `docs/PLAN-backlog-2026-12-showcase.md` item 2.1. Spec: `docs/PLAN-showcase.md` (parts 3 and 6).

Load first: `phase-training-authored-routine-serving`, `phase-training-prescription-precedence-and-dual-path`.

## Files to touch (only these)

- NEW `PhaseTraining/Data/ShowcaseRoutines.swift`
- `PhaseTraining/Data/CoachDatabase.swift` (one small read: routine goal by id)
- `PhaseTraining/Data/ExerciseFilters.swift` (one static lookup on `WorkoutGoalTile`)
- `PhaseTraining/Components/WorkoutTitleWheel.swift` (`WorkoutWheelOption` only; do not touch the `WorkoutTitleWheel` view)
- `PhaseTraining/Screens/TodayScreen+Wheel.swift` (fill the new card fields on the existing stops only; do NOT add showcase stops, change `wheelCap`, ordering, or `commitWheel`. That is item 2.2.)
- NEW `PhaseTrainingTests/ShowcaseRoutinesTests.swift`

You run `xcodegen generate` (two new Swift files). No other builder runs on this item.

## Design

### ShowcaseRoutines

```swift
enum ShowcaseRoutines {
    static let ids = [573, 574, 575, 576]
    static func workout(routineId: Int, memory: TrainingMemory, profile: DemographicProfile,
                        context: GeneratorContext = .empty) -> GeneratedWorkout?
}
```

- Calls `AuthoredRoutine.workout(forRoutineId:memory:context:focus:profile:)` with no `blockedBuckets`, no `timeBudget`, no `planWeek` (the routines carry no week progression).
- `context` defaults to `.empty` (same as the season sample stops, which call `generateLift` without one). The 2.2 caller may pass `planStore.makeGeneratorContext(memory:)` so the "target: X lb" hint shows; that choice belongs to 2.2.
- `focus`: `.upper` for 573 and 575, `.lower` for 574 and 576. Derive it from the id with a small switch or a dictionary in this file; anything not in `ids` returns nil from `workout` (guard first).
- Returns nil when the resolver returns nil or the workout has no exercises.

### Goal lookup

- `CoachDatabase.routineGoal(id: Int) -> String?`: `SELECT goal FROM routines WHERE id = ? LIMIT 1`, in the same style and `withLock` pattern as `authoredRoutineMeta(id:)` (around line 1793).
- `WorkoutGoalTile.tile(forGoal goal: String?) -> WorkoutGoalTile`: the first case whose `memberGoals` contains the goal, else `.other`.

### WorkoutWheelOption additions

Add, as `var` with defaults so existing call sites still compile:

- `showcaseRoutineId: Int? = nil`
- `goalLabel: String? = nil`
- `minutes: Int? = nil`
- `exerciseNames: [String] = []` (first 5 only)
- `static let showcasePrefix = "showcase:"`, `static func showcaseId(_ routineId: Int) -> String`, `var isShowcase: Bool`
- `static func showcase(routineId: Int, workout: GeneratedWorkout) -> WorkoutWheelOption`: id `showcaseId(routineId)`, title `workout.title`, subtitle nil, routineId nil, goalLabel from `WorkoutGoalTile.tile(forGoal: CoachDatabase.shared.routineGoal(id:)).label`, minutes `workout.estimatedMinutes`, exerciseNames first 5 of `workout.exercises.map(\.name)`.
- A helper that fills `minutes` and `exerciseNames` from a `GeneratedWorkout` (used by planned and sample stops).

Keep the type `Equatable`.

### Filling card fields on existing stops (TodayScreen+Wheel.swift)

- Planned: minutes and names from `todayPlan?.generatedWorkout` (if any). goalLabel: when that workout has an `authoredRoutineId`, the tile label for that routine's goal; otherwise nil. When an override is active, use the displaced stash's workout if `displacedPlanByDate` holds one (read the type to see whether it carries the workout); otherwise leave minutes/names empty. Conservative option if unclear: leave them empty while an override is active.
- Saved (`CustomRoutine`): exerciseNames from `exercises` sorted by `position`, first 5. minutes: `max(15, sum of AuthoredRoutine.estimatedSeconds(sets: ex.sets ?? 3, reps: ex.reps ?? "") / 60)`. goalLabel nil.
- Sample: minutes and names from the sample workout already in `distinct` (do not generate it twice). goalLabel nil (subtitle already carries the sport).

## Tests: new `PhaseTrainingTests/ShowcaseRoutinesTests.swift`

1. Every id in `ShowcaseRoutines.ids` resolves to a workout with >= 4 exercises for a full-gym profile. Build the memory/profile the way `AuthoredRoutineTests.testMTBPreSeasonRoutineBuildsRunnableWorkout` does (around line 162), with gym equipment.
2. A bodyweight-only profile: for each id, `workout` returns nil or a workout, never crashes; when non-nil, at least one exercise carries a "Swapped in for" note or the list differs from the full-gym list. Find how other tests build a bodyweight/no-equipment memory (grep `PhaseTrainingTests` for `equipment`).
3. Determinism: two calls with the same memory/profile return equal exercise id lists and titles for each id.
4. None of the 4 ids appears in `CoachDatabase.shared.authoredRoutineIds(sportSlug:phaseLabels:)` for any sport slug in `sport_categories`, across every phase label used by the selector (read `AuthoredRoutine.swift` around line 141 for how phase labels are built; passing every distinct `routines.phase` value is fine).
5. `WorkoutWheelOption.showcase(...)` for 573 gives goalLabel "Strength", for 575 "Muscle growth", exerciseNames.count <= 5, id `"showcase:573"`, `isShowcase` true.
6. An id outside the list returns nil.

## Done

- `xcodegen generate` run, build green.
- `-only-testing:PhaseTrainingTests/ShowcaseRoutinesTests` passes, and `-only-testing:PhaseTrainingTests/PlanStoreSeamsTests` still passes (it references `WorkoutWheelOption`).
- Grep the full log: `grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>` prints nothing.

## Slot

Slot A: `-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2' -derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Log to `/tmp/showcase-2.1-<class>.log`.

The local test runner hung on 2026-12-03 ("The test runner hung before establishing connection"). If it hangs again, retry once after `xcrun simctl shutdown 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 && xcrun simctl boot 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`. If it still hangs, confirm `xcodebuild build-for-testing` is green with the same destination and report the hang. Do not loop on it.

Do not commit. One final report: files changed, test classes run with pass/fail counts, decisions on anything this brief left open, anything outside scope.
