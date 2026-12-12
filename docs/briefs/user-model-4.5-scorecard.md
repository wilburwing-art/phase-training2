# Brief: user model 4.5, scorecard section

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 4.5. "Predicted versus actual per test week and lift, and the trend's running MAE against last value. Done: `BeliefScreenModelTests` passes with a scorecard case."

Agent: builder (Sonnet). Load skills: `dataviz`, `app-part-by-part-critique`.

## Files to touch (only these)

- `PhaseTraining/Data/UserModel/BeliefScreenModel.swift` (model)
- `PhaseTraining/Data/PlanStore+Belief.swift` (pass `store.testResults`)
- `PhaseTraining/Screens/Progress/BeliefScreen.swift` (new section)
- `PhaseTrainingTests/BeliefScreenModelTests.swift` (new cases)

No new files, so do not run `xcodegen generate` unless the build says a file is missing from the project.

## Inputs that already exist

- `TestResult` (`Data/UserModel/UserModelStore.swift`, `struct TestResult`): `id`, `lift`, `date`, `weight` (lb), `reps`, `e1RM` (lb), `predicted: Double?` (lb, the frozen trend line read at the test date; nil when no line was frozen before the test). `UserModelStore.testResults` reads them.
- `FrozenLiftPrediction` (same file): scored when `actual != nil`; `trendValue` is the frozen line at `scoredAt`; `lastValue` is the baseline.
- `LiftTrendScorecard.from(_:lift:)` (`Data/UserModel/LiftTrendScorecard.swift`) computes the pooled or per-lift MAE. Reuse its arithmetic rule (abs error of `trendValue` and `lastValue` against `actual`, scored predictions only).
- The model already converts lb to display units with `shown(_:)` (`usesImperial`, `BodyMetrics.lbToKg`). Use the same.

## Model design (BeliefScreenModel)

New init parameter `testResults: [TestResult] = []` (after `corrections`, keep defaults so existing call sites compile). New nested types and stored properties:

```swift
struct ScorecardTest: Equatable, Identifiable {
    let id: UUID                // TestResult.id
    let lift: StrengthStandards.CanonicalLift
    let date: Date
    let actual: Double          // display unit, the tested e1RM
    let predicted: Double?      // display unit
    let text: String
}
struct ScorecardWeek: Equatable, Identifiable {
    let weekStart: Date         // calendar.dateInterval(of: .weekOfYear, for: date).start
    let tests: [ScorecardTest]
    var id: Date { weekStart }
}
struct RunningMAEPoint: Equatable, Identifiable {
    let date: Date              // scoredAt of the pair that ends this point
    let pairs: Int              // cumulative count
    let trendMAE: Double        // display unit, cumulative mean
    let lastValueMAE: Double    // display unit, cumulative mean
    var id: Date { date }
}

let scorecardWeeks: [ScorecardWeek]     // newest week first
let runningMAE: [RunningMAEPoint]       // oldest first
let scorecardSummary: String
```

Rules:

1. Test rows: one per `TestResult` with `date <= now`. Group by the calendar's `.weekOfYear` interval start. Weeks newest first. Within a week, order by the index of `lift` in `StrengthRateFit.mainLifts`, then by date. If two results share a lift in one week, keep both.
2. Row text, numbers rounded to whole display units, `u` = "lb" or "kg":
   - predicted present: `"Tested \(set) for \(actual) \(u). The trend said \(predicted) \(u)."` followed by `" \(abs diff) \(u) over."`, `" \(abs diff) \(u) under."`, or `" Right on."` when the rounded difference is 0. `set` = `"\(weight) \(u) x \(reps)"` with weight in display units, rounded.
   - predicted nil: `"Tested \(set) for \(actual) \(u). No trend was frozen before this test."`
3. Running MAE: pool every lift. Take scored predictions (`actual` and `trendValue` non-nil), sort by `scoredAt` (tie: `frozenAt`), and emit one point per pair with the cumulative mean abs error of `trendValue` and of `lastValue` against `actual`, in display units. Unscored predictions are skipped. Predictions scored after `now` are skipped.
4. Summary:
   - no points: `"No checks scored yet. Each week the trend is frozen and checked against your next lift."`
   - otherwise, from the last point: `"Over \(pairs) checks the trend has been off by about \(trendMAE) \(u), your last lift by about \(lastValueMAE) \(u)."`

## View (BeliefScreen)

A `scorecardSection(model)` placed after `liftTrendSection` and before `correctionsSection`, header "SCORECARD", same `card`/`header`/`emptyLine` helpers as the other sections.

- Summary line in body style.
- When `runningMAE.count >= 2`, a small Swift Charts line chart (height about 140, same styling as `trendChart`): two `LineMark` series, "Trend" and "Last lift", x = date, y = MAE. Accessibility label giving both final values. Follow the `dataviz` skill for colors and legend.
- Test weeks: when `scorecardWeeks` is empty, `emptyLine("No test weeks yet. Turn on Test weeks in Profile to check the trend against a real top set.")`. Otherwise one card per week titled "Week of \(weekStart, month abbreviated + day)", each test as a row: lift label (`row.lift.label`) then the text.
- Identifiers: section `belief-scorecard`, each week card `belief-scorecard-week-<yyyy-MM-dd>`, each test `belief-scorecard-test-<lift rawValue>`.

## Tests (BeliefScreenModelTests, use the file's Denver calendar helpers)

Add at least:

- `test_scorecard_noData_emptyWeeksAndNoChecksSummary`
- `test_scorecard_groupsTestsByWeek_newestFirst_liftOrder`: three results, two in one week (bench and squat, put squat second by date) and one in the week before; assert week order, lift order within the week, and one row's exact text for over, one for under, and a nil-predicted row.
- `test_scorecard_runningMAE_cumulative_skipsUnscored`: three scored predictions given out of `scoredAt` order plus one unscored; assert 3 points in date order and the cumulative values, and the summary text.
- `test_scorecard_kgConvertsRowsAndMAE`

## Done

- `BeliefScreenModelTests` passes (all existing cases plus the new ones).
- `UserModelEntitlementTests` still passes.
- App target builds.

## Slot

Slot A: iPhone 17 Pro, UDID `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first xcodebuild. Scheme `PhaseTraining`, project `PhaseTraining.xcodeproj`. Send the full log to a file and grep: `grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.

Do not commit. One final report: files changed, classes run with pass counts, decisions on anything this brief left open, anything outside scope.
