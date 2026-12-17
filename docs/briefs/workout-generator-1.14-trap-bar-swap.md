# Workout generator 1.14: a barbell owner's trap bar day becomes a real deadlift

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.14.

Files: `db/source/exercise_substitutions.json`, `db/source/exercises.json`, `db/source/slot_movements.json`, `db/coach.db` and `PhaseTraining/Resources/coach.db` (both from `python3 scripts/db/build_db.py`), `PhaseTraining/Data/TestWeek.swift`, `PhaseTrainingTests/TestWeekPlannerTests.swift`, `PhaseTrainingTests/AuthoredRoutineTests.swift`, `PhaseTrainingTests/SlotMovementTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` first. No new Swift file, so no `xcodegen generate`.

## Measured 2026-12-17

- 451's substitutes are 58 (lower_intensity, pre_event_safe) and 61 (home_friendly, low_energy). 16 `routine_exercises` rows name 451.
- 59 is rated `advanced`, so the swap's difficulty ceiling refuses it for an intermediate. 19 intermediate routines already prescribe it, the barbell test (581) among them, and Sumo Deadlift (916) is rated intermediate.
- 59 and 451 carry the same injury contraindications, so the swap opens nothing an injury closes.

## Rulings

1. Failing cases first. Write the new tests, run them against unchanged code, and record the failure lines.
2. Add one row to `exercise_substitutions.json` beside the other 451 rows: substitute 59, `equipment_swap`, score 0.9, with a note that it is the same heavy pull from the floor with the bar in front, so expect a little less weight. `equipment_swap` ranks ahead of 58's contexts and 0.9 beats 61's 0.7.
3. Re-rate 59 from `advanced` to `intermediate` in `exercises.json`, and its `min_experience` in `slot_movements.json` to `intermediate` (1.3's rule: take the catalog difficulty). The swap code and its ceiling do not change. `SlotMovementTests.test_suits_gatesByExperience` pins the old gate: move its advanced check to `deficit-deadlift` (918, tier main, advanced) and add that 59 suits an intermediate and still refuses a beginner.
4. `TestWeek.apply`: with the new substitute, the trap bar test resolves to a Conventional Deadlift row and passes the main-lift check, so the day would be titled as a trap bar test while serving a barbell. Serve the trap bar test only when the built workout still has a trap or hex bar deadlift. When it does not (nil build, or swapped), build `test-week-deadlift` and serve that if it holds a deadlift. Otherwise the day keeps its deload workout, as now. Put the "trap or hex" name check in one helper that `deadliftSlug` also uses. `lift(forRoutineId:)` and the two callers in `PlanStore` stay as they are.
5. The fallback runs trap bar to barbell only. The reverse is out of scope.
6. JSON edits are minimal: keep each file's layout and row order, so the diff shows only the changed rows. Do not run the source export script (see 1.16).

## Tests

- `TestWeekPlannerTests`: a barbell owner with no trap bar (real coach.db build through `TestWeek.workout`, intermediate) whose newest logged deadlift is a trap bar one gets routine 581 with Conventional Deadlift. Full gym with the same log still gets the trap bar test. A case where neither test builds keeps the deload workout.
- `AuthoredRoutineTests`: for a barbell owner, every routine naming 451 that does not already hold 59 swaps it to 59 at intermediate and at advanced; also with a kettlebell owned. For a beginner, any swap for 451 is rated beginner, or the row is dropped.
- Use the app's own equipment cases for the barbell owner. If no case gives a barbell without a trap bar, say so in the report and build the allowed set by hand.

## Done

These pass, one class at a time, full log to a file, grepped as CLAUDE.md says: `TestWeekPlannerTests`, `AuthoredRoutineTests`, `SlotMovementTests`, `WeeklySetBandsTests`, `FilterCompositionTests`, `SeasonInvariantTests`, `GeneratorWeekInvariantTests`, `SorenessSelectionTests`, `CoachDatabaseTests`. The re-rate lets the season engine offer 59 to intermediates, so a failure in the last six is a finding to report with its assertion, never an expectation to loosen.
`bash scripts/db/verify_coachdb_sync.sh` exits 0, and so do `python3 scripts/db/test_build_db.py` and `python3 scripts/db/audit_slot_muscles.py`.

Do not commit, and do not edit the backlog. Stop after the same test fails the same way three times. Return one final report: files changed, the pre-fix failures, classes run with pass counts, decisions made, anything outside scope.

## Follow-up after review (replaces ruling 4)

Review finding: a nil trap bar build can also mean sore quads. Quads are a primary for 451 and not for 59, so ruling 4 gave a trap bar owner the barbell test on a sore day, where the lift should stay open for a later day.

1. Choose the deadlift test before building. Add `TestWeek.canServeTrapBar(memory:profile:) -> Bool`: true when `AuthoredRoutine.resolvedRows` for routine 582, with the same profile, preferences and experience that `AuthoredRoutine.workout` passes, holds a row named as a trap or hex bar deadlift. It takes no muscle recovery input.
2. `TestWeek.apply` takes a `trapBarServable: Bool` with no default value, so a new caller has to answer it. The slug step turns `trapBarDeadliftSlug` into `deadliftSlug` when it is false. Both callers (`PlanStore.swift`, `PlanStore+Generation.swift`) pass `canServeTrapBar`.
3. Remove the private `test(for:slug:build:)` fallback and put `apply`'s guard back to one build per day with the plain main-lift check. The comment in `applyTestWeek` about a blocked prime mover is then true again.
4. Tests in `TestWeekPlannerTests`: pass `trapBarServable: true` in the existing hand-built cases. Keep the barbell owner case, and run it for a beginner too. Replace the nil-build fallback case with: a full gym lifter with a trap bar log whose quads are blocked on the day keeps the deload workout and gets the trap bar test on a later unblocked day. Show that this case fails on the code before this follow-up. Add a store-level case (the `makeStore` fixture, a barbell owner, trap bar logged) that the generated week serves routine 581, so the `PlanStore` wiring is covered. If the fixture's week has no deadlift day for a barbell owner, call `applyTestWeek` on a hand-built plan instead.

Must pass: `TestWeekPlannerTests`, `AuthoredRoutineTests`, `SlotMovementTests`. Same slot, same reporting rules, no commit.
