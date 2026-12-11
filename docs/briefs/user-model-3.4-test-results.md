# Brief: user model 3.4, test results and calibration

Backlog: `docs/PLAN-backlog-2026-12-user-model.md` item 3.4.
Builder: builder-heavy. Slot A (iPhone 17 Pro, UDID
3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`).
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before
the first xcodebuild. This builder runs `xcodegen generate` (two new files).
Skills to load: `swift-codable-added-field-breaks-old-payloads`,
`phase-training-xcodebuild-test-failed-grep-full-log`.
Do not commit.

## Problem

A lifter who runs a test week logs a top set per main lift, and nothing keeps
it: `UserModelStore.testResults` (`pt_test_results`, in the backup envelope
since 1.3) has no writer. The lift trend treats a test triple like any other
weekly top set, so a deliberate max effort counts the same as a tired
Tuesday.

## Design

1. `TestResult` (`Data/UserModel/UserModelStore.swift`):
   - add `var predicted: Double? = nil`: the frozen trend line read at the
     test date. Nil when no prediction for that lift was frozen before the
     session.
   - change `sessionId: UUID?` to `sessionId: TimeInterval?` so it holds
     `SavedSession.id` (the session's start time). No code writes test
     results yet, so no stored payload carries a UUID there. Keep both
     fields optional so a payload without them still decodes; add a test
     that decodes one.
2. `TestWeek` (`Data/TestWeek.swift`): `static func lift(forRoutineId:) -> Lift?`,
   the inverse of `routineIdBySlug` (both deadlift slugs map to `.deadlift`).
3. New `Data/UserModel/TestResults.swift`, pure:
   `enum TestResults { static func record(session: SavedSession, outcome: DayOutcome, predictions: [FrozenLiftPrediction], existing: [TestResult], liftForRoutineId: (Int) -> Lift?) -> [TestResult] }`
   - Start from `existing` minus any entry whose `sessionId == session.id`
     (a re-record replaces).
   - A session is a test when `outcome.plannedRoutineId` maps to a lift and
     `outcome.kind` is `.asPlanned` or `.modified`. A `.switched` day ran
     something else, so it writes nothing.
   - Top set: from `TwinInputs.sets(from: [session])`, the sets whose
     `StrengthRateFit.mainLift(named:)` is that lift with weight > 0; the
     highest `e1RM`, ties to the heavier weight. None: write nothing.
   - `date = session.startTime` (the date `TwinInputs` gives every set, so
     it lands on the same day as the lift trend's observation).
   - `predicted`: among `predictions` for that lift with
     `frozenAt <= session.startTime`, the latest by `frozenAt`; value
     `mid + (slopePerDay ?? 0) * days(frozenAt → session.startTime)`.
4. `PlanStore.recordOutcome` (`PlanStore+DayOutcomes.swift`): after
   `insertOutcome`, before `refreshLiftTrendPredictions`, call
   `TestResults.record` with `UserModelStore(defaults: defaults)` and write
   `testResults` back only when it changed. Use `TestWeek.lift(forRoutineId:)`.
5. Lift trend weights test points double (`Data/UserModel/LiftTrend.swift`):
   - `static let testWeight = 2.0`.
   - Both inits gain `testResults: [TestResult] = []` (the observations init
     also a `calendar: Calendar = .current`).
   - In `predict`, an observation's recency weight is multiplied by
     `testWeight` when a test result for the same lift falls on the same
     calendar day. A week whose top set was not the test keeps weight 1;
     record that limit in the file header.
   - `LiftTrendPredictions.freeze` gains `testResults: [TestResult] = []`
     and passes it on; `PlanStore.refreshLiftTrendPredictions` passes
     `store.testResults`.

## Out of scope

Showing results (4.5), refinement skipping test days (3.5), soreness (3.6),
any change to how `score` reads actuals.

## Done

New `TestResultTests` covering:
- an `.asPlanned` test-routine session writes one result: lift, top-set
  e1RM, weight, reps, date, sessionId;
- `predicted` equals the frozen line read at the session date, and is nil
  with no earlier prediction;
- a `.switched` day and a non-test routine write nothing;
- re-recording the same session leaves one result;
- a payload with neither `predicted` nor `sessionId` decodes;
- `LiftTrend` with a test result on an observation's day gives the same
  `mid` and `slopePerDay` (to 1e-9) as the observations init with that
  observation listed twice, and a different `mid` than without the test;
- `PlanStore.recordOutcome` on a plan day serving a test routine writes the
  result to `UserModelStore` (use the PlanStore setup `DayOutcomeTests` or
  `LiftTrendScorecardTests` already uses).

These classes pass on slot A, each run with `-only-testing`, full log to a
file, grepped with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`:
TestResultTests, LiftTrendTests, LiftTrendScorecardTests,
UserModelStoreTests, TestWeekPlannerTests, DayOutcomeTests,
BackupManagerTests, BackupCoordinatorTests, CloudBackupTests.

Final report: files changed, each class with pass/fail counts, decisions on
anything this brief left open, anything found outside scope.
