# Brief: user model 4.3, lift trend chart

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 4.3. Spec: `PLAN-user-model.md` part 4 and "Gates".

Load the `dataviz` skill before writing chart code.

## What to build

A "LIFT TRENDS" section on the belief page, after "WHEN YOU TRAIN". One row per
`StrengthRateFit.mainLifts` lift, in that order (bench, squat, deadlift, ohp).

- Gate passed (`LiftTrendScorecard.from(predictions, lift:).passes`): a Swift
  Charts chart. Points are the lift's logged weekly top-set e1RMs. The band is
  the frozen predictions for that lift: an `AreaMark` from `low` to `high` and a
  `LineMark` at `mid`, each at `frozenAt`. Under the chart, one line:
  "Off by about X on average, against Y for your last lift." (trend MAE,
  last-value MAE, rounded, in the display unit).
- Gate not passed, pairs under 30: "n of 30 checks so far".
- Gate not passed at 30+ pairs (trend MAE not under last value):
  "n checks so far. The trend has not beaten your last lift yet."

## Files

1. `PhaseTraining/Data/UserModel/BeliefScreenModel.swift` (pure logic)
   - New `struct LiftTrendRow: Equatable` with: `lift`, `scorecard: LiftTrendScorecard`,
     `points: [ChartPoint]`, `band: [BandPoint]`, `gateText: String?`, `caption: String?`.
     `ChartPoint { date, value }`, `BandPoint { date, low, mid, high }`; values in the
     display unit.
   - `points` and `band` are empty when the gate is not passed, so the view
     cannot draw a gated lift. `gateText` is nil when passed; `caption` is nil when gated.
   - Points: observations for the lift with `date > now - LiftTrend.windowDays days`
     and `date <= now`, oldest first. Band: predictions for the lift with
     `frozenAt` inside the same window, oldest first.
   - e1RM and predictions are stored in lb. Convert with `BodyMetrics.lbToKg`
     when `usesImperial` is false, as `ExerciseStrengthSection.swift:88` does.
     Caption unit "lb" or "kg".
   - Add `let liftTrends: [LiftTrendRow]`. Add init params with defaults so the
     existing tests compile untouched: `strengthObservations: [StrengthObservation] = []`,
     `predictions: [FrozenLiftPrediction] = []`, `usesImperial: Bool = true`.
     The existing `observations: Int` param stays.
   - Use `LiftTrendScorecard.requiredPairs` in the gate text, not a literal 30.
2. `PhaseTraining/Data/PlanStore+Belief.swift`: pass `observations` (the array
   it already has), `UserModelStore(defaults: defaults).predictions`, and
   `memory.usesImperial`.
3. `PhaseTraining/Screens/Progress/BeliefScreen.swift`: `liftTrendSection`, one
   `card` per row, accessibility identifier `belief-lift-<lift.rawValue>`.
   Chart style follows `ExerciseStrengthSection.swift:129` (`Color.accent`,
   `.chartYScale(domain: .automatic(includesZero: false))`). The band uses
   `Color.accent.opacity(0.18)`. Give the chart an `accessibilityLabel` that
   states the latest point and the latest band (VoiceOver cannot read the marks).
   Fixed chart height 140.
4. `PhaseTrainingTests/BeliefScreenModelTests.swift`: add cases.
   - gated, few pairs: 5 scored predictions for squat, gate text "5 of 30 checks so far",
     points and band empty, caption nil.
   - gated at 30+ pairs: 30 scored pairs where trend error >= last-value error,
     gate text names 30 checks and "has not beaten".
   - passing: 30 scored bench pairs with trend error below last-value error,
     plus observations inside and outside the 84-day window: points hold only
     the in-window ones, oldest first; band holds the in-window predictions;
     gate text nil; caption present.
   - kg: `usesImperial: false` converts point values and band values.
   - no data: every main lift present with "0 of 30 checks so far".

No new Swift file, so no `xcodegen generate` is needed. If you do add one,
run `xcodegen generate` (you are the only builder on this item).

## Done

- `BeliefScreenModelTests` passes (old 6 plus the new cases).
- `LiftTrendScorecardTests` still passes.
- `xcodebuild build` of the app scheme compiles `BeliefScreen.swift`.

## Slot

Slot A: `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
`-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2'`
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`
Full log to a file; grep with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.

Do not commit. Return one final report: files changed, classes run with
pass/fail counts, decisions on anything this brief left open, anything out of scope.
