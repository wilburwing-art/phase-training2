# Backlog: showcase routines on Today (December 2026)

Spec: `docs/PLAN-showcase.md`. Written 2026-12-02 against commit cf712c00
(build 172). Line numbers come from a static read on that date; re-measure
before building.

Test command for every item below (one class at a time, full log to a file):

```
xcodebuild test -project PhaseTraining.xcodeproj -scheme PhaseTraining \
  -destination 'id=<UDID from xcrun simctl list devices available>' \
  -only-testing:PhaseTrainingTests/<Class> > /tmp/showcase.log 2>&1
grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" /tmp/showcase.log   # expect no output
```

6 items, 30 h.

## Phase 0: owner decisions

- [x] **Surface (owner decision).** Today's existing title wheel, for all users. Answered 2026-12-02.
- [x] **Tile size (owner decision).** A large card pager (about 60% of the screen: title, goal chip, minutes, 5 exercise names) replaces the title wheel. Swiping it swaps today's workout below. A full-screen pager with its own Start button was rejected. Answered 2026-12-02.
- [x] **Order and cap (owner decision).** Planned, showcase (4), saved, season samples. `wheelCap` 10. Answered 2026-12-02.
- [x] **Starting set (owner decision).** Upper/lower × strength/hypertrophy replace Abs, Hang and Legs. Abs and Hang go to Not scheduled. Answered 2026-12-02.
- [x] **"X or Y" slots (owner decision).** The first-named exercise is authored and the second is an `exercise_substitutions` row. Answered 2026-12-02.
- [x] **Core and arm slots (owner decision).** The planner picks them from the catalog and the owner reviews them in 1.1. Answered 2026-12-02.
- [x] **Shape (owner decision).** Single finished sessions with no week progression. Answered 2026-12-02.
- [x] **Serving (owner decision).** Wheel and Library only. No `routine_sports` tag, and they are never auto-served on planned days. Answered 2026-12-02.
- [ ] **Local test runner hangs (device action).** 2026-12-03: `xcodebuild test` with `-only-testing:PhaseTrainingTests/AuthoredRoutineTests` printed "The test runner hung before establishing connection" on slot A and slot B, also after `killall com.apple.CoreSimulator.CoreSimulatorService` and a fresh boot. The app itself launches and stays up on slot B. Choices: reboot the Mac (recommended, clears testmanagerd and lets /next gate items locally again) or keep ticking from main CI only (every /next ends `uncommitted` and waits a CI cycle). Done: the command above prints `Executed` with 0 failures.

## Phase 1: data

- [x] **1.1 Author the four showcase routines (6 h, data, builder).** Append routines 573 to 576 to `db/source/routines.json` (Upper Body Strength, Lower Body Strength, Upper Body Hypertrophy, Lower Body Hypertrophy; goal `strength` or `hypertrophy`; phase `base`; environment `gym`; difficulty `intermediate`; 50 to 60 min; `tags` as a JSON string) and their rows to `routine_exercises.json` (ids from 2866), using the exercise ids in the spec table. Strength: 4 × 4-6 main lift at 3 min rest, accessories 3 × 6-10, RPE 7-8. Hypertrophy: 3 to 4 × 8-15 at 60 to 90 sec, RPE 8. Supersets use `superset_group`. Add the `exercise_substitutions` row 450 → 931 (Front Squat → Leg Press) with a `context` the schema CHECK at `db/source/_schema.sql:85` allows. No `routine_sports` rows. Run `python3 scripts/db/build_db.py`. Commit the JSON and both dbs together. Load: `phase-training-coachdb-add-exercise-source-pipeline`, `validate-new-rows-against-schema-checks`. Done: build_db exits 0, and `sqlite3 db/coach.db "select count(*) from routine_exercises where routine_id between 573 and 576"` prints 23. `AuthoredRoutineTests` passes, which shows no sport's selection changed. The core and arm picks (Pallof Press 63 + Hanging Knee Raise 976, Barbell Curl 946 + Overhead Cable Triceps Extension 955, Cable Crunch 973 + Dead Bug 1205) are listed in the commit message for owner review. Built 2026-12-03: 23 rows, substitution context `equipment_swap`. Tick after AuthoredRoutineTests passes in main CI (the local runner hung on both slots, see the device action in Phase 0). Ticked 2026-12-03: AuthoredRoutineTests 61/61 passed in main CI run 47147163420 (commit a2ee3f5c).
- [x] **1.2 "Muscle growth" Library goal tile (3 h, UI wiring, builder, after 1.1).** Add a `hypertrophy` case to `WorkoutGoalTile` (`PhaseTraining/Data/ExerciseFilters.swift:317`) with `memberGoals` `["hypertrophy"]` and the localized label "Muscle growth". Place it after Strength in `allCases`. `LibraryScreen.swift:441` renders it with no further change. Load: `phase-training-localize-label-coach-prompt-coupling`. Done: `WorkoutCategoryTests` passes, and its `testGoalTilesPartitionEveryRoutine` now counts routines 575 and 576 under the new tile. Built 2026-12-03 (tile, label, symbol `figure.strengthtraining.traditional`, plus a 575/576 assertion in the partition test); local runs hung before the test runner connected on both slots, so tick after WorkoutCategoryTests passes in main CI. Ticked 2026-12-03: WorkoutCategoryTests 12/12 passed in main CI run 47158805810 (5b05216).

## Phase 2: wheel logic

- [ ] **2.1 Showcase stop model and session builder (5 h, logic, builder-heavy, after 1.1).** New `PhaseTraining/Data/ShowcaseRoutines.swift` with `static let ids = [573, 574, 575, 576]` and `static func workout(routineId:memory:profile:) -> GeneratedWorkout?`. It calls `AuthoredRoutine.workout(forRoutineId:…)` (`Data/AuthoredRoutine.swift:408`) with a `GeneratorContext` built the way `WorkoutGenerator.swift:225-238` builds one, with no blocked buckets and no time budget. Extend `WorkoutWheelOption` (`Components/WorkoutTitleWheel.swift:28`) with `showcaseRoutineId: Int?`, `showcaseId(_:)` under a `showcase:` prefix, and card fields `goalLabel`, `minutes` and `exerciseNames` (first 5). Fill those for every stop kind. Load: `phase-training-authored-routine-serving`, `phase-training-prescription-precedence-and-dual-path`. Done: new `ShowcaseRoutinesTests` passes. It covers each id resolving to ≥ 4 exercises for a full-gym profile, a bodyweight-only profile getting swapped rows or nil but never a crash, determinism across two calls, and none of the 4 ids appearing in `CoachDatabase.authoredRoutineIds` for any sport. Built 2026-12-03 (brief `docs/briefs/showcase-2.1.md`): `ShowcaseRoutines.workout` takes an optional `context` (default `.empty`), so 2.2 decides whether showcase stops get load hints; card fields filled on planned, saved and sample stops; `build-for-testing` green. Local runs hung before the test runner connected on slots A and B, so tick after ShowcaseRoutinesTests and PlanStoreSeamsTests pass in main CI. Main CI run 47170062762 (be97c4c7) failed one test, `testSavedOptionOrdersByPositionAndEstimatesMinutes` (44 vs 39 min): the test sum left out the nil-sets row, which counts as 3 sets as `CustomRoutine.swift:93` serves it; expectation fixed 2026-12-03, still tick after both classes pass in main CI.
- [ ] **2.2 Wheel order, cap and commit (4 h, logic, builder-heavy, after 2.1).** In `PhaseTraining/Screens/TodayScreen+Wheel.swift`, set `wheelCap` to 10 and build the stops in order: planned, showcase (skip nil), saved, samples. Showcase stops do not need `primarySport`. Add a `reason:` parameter to `PlanStore.switchWorkout(on:toSampleId:workout:title:)` (`Data/PlanStore+TodayWorkoutSwitch.swift:39`), with the existing season text as the default and "A showcase session" for showcase stops. Add a showcase branch in `commitWheel`. Drop the `wheelOptions.count > 1` guard at `TodayScreen.swift:105`. Load: `phase-training-planstore-mutation-seams-and-week-caps`, `phase-training-overrides-persist-intent-not-output`. Done: `PlanStoreSeamsTests` passes with new tests `test_showcaseSwitch_stashesPlannedDayAndRestores` and `test_wheelOrderPlannedShowcaseSavedSamples`, and the existing `test_sampleSwitch_stashesPlannedDayAndRestores` still passes.

## Phase 3: card pager UI

- [ ] **3.1 WorkoutCardPager replaces the title wheel (8 h, UI, builder, after 2.2).** New `PhaseTraining/Components/WorkoutCardPager.swift`: a horizontal `.viewAligned` pager with cards about 60% of the screen height showing the title (`.displayL`), goal chip, minutes and up to 5 exercise names. It keeps the pips, SEE ALL (`today-wheel-see-all`), the selection haptic, `scrolledId` commit, the `.adjustable` VoiceOver action, the `today-workout-wheel` identifier and the Dynamic Type growth. Wire it into `TabHeader.WheelConfig` (`Components/TabHeader.swift`). Move `WorkoutWheelOption` into the new file and delete `WorkoutTitleWheel.swift`. Run `xcodegen generate` after the file changes. Load: `phase-training-tab-time-horizon-rule`, `phase-training-tap-budget-is-a-floor`, `swiftui-fixed-height-from-row-constant`. Done: `xcodebuild build` green, and `snapshot_ui` on Today for a fresh `--ui-test-onboarded --ui-test-reset` user shows the card with "Upper Body Strength" one swipe right of the planned card, at default and AX5 text sizes.
- [ ] **3.2 Wheel UI tests for showcase (4 h, UI wiring, builder, after 3.1).** In `PhaseTrainingUITests/WorkoutWheelUITests.swift`, replace `testNoWheelWhenThereAreNoSavedWorkouts` (now false, since every user has showcase stops) with `testFreshUserSeesShowcaseStops`. Add `testSwipingToShowcaseSwapsTodaysList` (swipe once, "Barbell Bench Press" appears in the list, swipe back, "Bench Press" plan restored), and keep `testSwipingTheTitleSwitchesTodaysWorkout` green against the card. Load: `phase-training-xcuitest-recipe`. Done: `-only-testing:PhaseTrainingUITests/WorkoutWheelUITests` passes and the grep above prints nothing.

## Not scheduled

- Abs showcase routine (from the 2026-11-17 starting set).
- Hang training showcase routine (hangboard and dead-hang work).
- Keeping a showcase choice through a full plan regeneration.
