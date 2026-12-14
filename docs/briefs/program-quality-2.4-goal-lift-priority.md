# Brief: program quality 2.4, goal lifts get priority on complement days

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 2.4.
Builder: builder-heavy. Skill to load: `phase-training-generator-bias-weight-pool-not-reorder`
(read its status note: the live engine ranks with a comparator, so the bias is a comparator key).

## Problem

A user who sets "Bench your bodyweight" gets the same complement days as a user with no goal.
`TrainingMemory.userGoals` has no reader outside the Progress card, the Profile summary and the
milestone notifier (`grep -rn userGoals PhaseTraining`).

## Design (decided, do not reopen)

1. `PhaseTraining/Data/GoalTemplate.swift`: add `var liftNames: Set<String>` on `GoalTemplate`,
   lowercased catalog names (general-fitness and sport pools in coach.db) that train the goal's lift.
   Empty for `.fiveKUnder25` and `.climbsHundredPerMonth`.
   - benchBodyweight: `barbell bench press`, `dumbbell bench press`
   - pullUpUnweighted: `pull-up`, `chin-up`, `neutral-grip pull-up`
   - deadliftTwoXBodyweight: `trap bar deadlift`, `romanian deadlift (barbell)`, `dumbbell romanian deadlift`
   - squatOnePointFiveXBodyweight: `barbell back squat`, `front squat (barbell)`
   - ohpThreeQuartersBodyweight: `barbell overhead press (strict)`, `dumbbell overhead press`, `seated dumbbell press`
   Verify each name exists: `sqlite3 db/coach.db "select distinct lower(name) from sport_movements"`.
2. `PhaseTraining/Data/SportSeason/AthleteState.swift`: `var goalLiftNames: Set<String> = []`
   (defaulted empty so hand-built states keep today's output). `AthleteState.from` sets it to the
   union of `memory.userGoals.map(\.template.liftNames)`.
3. `PhaseTraining/Data/SportSeason/SportSeasonGenerator.swift`, the slot comparator in
   `generateSession` (around the affinity tiebreak, `athlete.affinity(for:)`): on complement
   sessions only (`complement != nil`), a movement whose lowercased name is in
   `athlete.goalLiftNames` ranks ahead of one that is not, placed IMMEDIATELY BEFORE the affinity
   comparison. That keeps it inside the rotation tier and below primary demand, push, sore, load and
   low-fatigue keys: it changes which movement serves a demand, never whether, and a rejected or
   recent goal lift still rotates out. Do not touch the backfill sort (it does not chase favorites)
   and do not touch sport sessions.
4. Not in `planInputsHash`: a goal biases the next generation without rebuilding the current week,
   same as `exerciseAffinities`. Update the `userGoals` probe's `skipReason` in
   `PhaseTrainingTests/ProfileFieldCoverageTests.swift` to say it now feeds complement-day selection
   but stays out of the hash on purpose (keep both mutators nil).
5. Update the comparator comment and the skill's status note list of comparator keys
   (`.claude/skills/phase-training-generator-bias-weight-pool-not-reorder/SKILL.md`, one line).

## Test: new `PhaseTrainingTests/GoalLiftPriorityTests.swift`

Build memories the way `SessionMixTests.memory(...)` does (copy the helper, full gym, intermediate).
For a fleet of leg-dominant and general sports (`alpine-skiing`, `snowboarding`, `running`,
plus any sport `SessionMixTests` already uses), every `SeasonPhase`, weeks 1 to 12, complement
focuses that include pressing (`upperBody`, `pushCore`, `upperPush`):
- `test_benchGoal_raisesBenchShareOfComplementDays`: count sessions containing a bench lift
  (name in `GoalTemplate.benchBodyweight.liftNames`) with no goal vs with a bench goal. Assert the
  goal count is strictly higher and print both counts.
- `test_noGoal_leavesOutputUnchanged`: `AthleteState.from` of a memory with `userGoals = []`
  generates exercise-id lists identical to a hand-built state with `goalLiftNames = []` for the
  same inputs; and a memory with only `.fiveKUnder25` / `.climbsHundredPerMonth` goals generates
  output identical to no goal.
- `test_goalLiftNames_existInCatalog`: every name in every template's `liftNames` is a
  `sport_movements` name in the bundled coach.db (use the `CoachDatabase.shared` query helpers or
  a direct read; a renamed catalog row must fail this test).
- One sport-session check: with a bench goal, `generateWeek` for a sport session (complement nil)
  is identical to no goal.

## Done

All green, run one class at a time:
`GoalLiftPriorityTests`, `SeasonInvariantTests`, `GeneratorWeekInvariantTests`,
`ProfileFieldCoverageTests`, `SessionMixTests`, `ExerciseSwapMemoryTests`.

## Slot and project

- Slot A: UDID `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
  `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
  Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first xcodebuild.
- This builder runs `xcodegen generate` (new test file).
- Full log to a file; grep `failed \(|with [1-9][0-9]* (test )?failure|error:`.
- Do not commit. Three identical failures: stop and report.
