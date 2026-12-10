# Brief: user model 1.5, lift trend

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.5.
- Files: `PhaseTraining/Data/UserModel/LiftTrend.swift` (new), `PhaseTrainingTests/LiftTrendTests.swift` (new). Touch nothing else.
- Skill: `phase-training-generator-eval-method-portfolio` (skim for the scoring stance; this item only builds the predictor). Read `PLAN-user-model.md` part 4 ("Lift trend") and "Gates", `PhaseTraining/Data/UserModel/StrengthRateFit.swift` (`StrengthObservation`, `weeklyTopSets`), `UserModelStore.swift` (`FrozenLiftPrediction`, the stored shape 1.6 will fill), `Twin/TrainingLoadModel.swift` (`LoadSet`).
- Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` first. This builder runs `xcodegen generate` (new files).
- Done: `LiftTrendTests` passes, and `StrengthRateFitTests` still passes. Do not commit.

## Design

### Inputs

- Observations are `StrengthObservation` from `StrengthRateFit.weeklyTopSets` (one top set per main lift per calendar week). Reuse it; do not write a second top-set extractor. Corrections (4.4) reach this model through that function's `isExcluded`.
- Two initialisers: `init(observations: [StrengthObservation])` and `init(sets: [LoadSet], isExcluded: (Date) -> Bool = { _ in false }, calendar: Calendar = .current)` that calls `weeklyTopSets`.

### API

```swift
struct LiftTrendBand: Equatable, Sendable {
    let mid: Double
    let low: Double
    let high: Double
    let points: Int
}

struct LiftTrend: Sendable {
    func predict(lift: StrengthStandards.CanonicalLift, at date: Date) -> LiftTrendBand?
}
```

The stored record in `UserModelStore.swift` is `FrozenLiftPrediction`; the return value here is `LiftTrendBand`, whose mid, low and high map onto it in 1.6.

### Window and weights

- Points used for `predict(lift:at:)`: that lift's observations with `date <= at` and `date > at - 84 days` (12 weeks). Nothing after `at` is read, so 1.6 can freeze a prediction and score it later without peeking.
- Nil when fewer than 4 points sit in the window, or when all points share one day (no spread for a slope).
- x is days from `at` (negative for the past), so `at` is x = 0 and the intercept is the mid.
- Recency weight `w = 0.5 ^ (age / 42)`, age in days before `at` (half-life 6 weeks).
- Weighted least squares line `y = a + b x`.

### Band (80%, matching the 10th to 90th range in 1.4)

With normalised weights `v_i = w_i / sum(w)`, weighted mean `xbar = sum(v x)`, `d_i = x_i - xbar`, `Sxx = sum(v d^2)`:

- Effective count `nEff = 1 / sum(v^2)`.
- Residual variance `s2 = sum(v r^2) * nEff / max(nEff - 2, 1)`.
- Noise floor: `s = max(sqrt(s2), 0.02 * weighted mean e1RM)`. A flat, noiseless history still gets a band, because a logged top set varies day to day.
- Prediction variance at x0 = 0: `s^2 * (1 + sum(v^2) + (0 - xbar)^2 * sum(v^2 d^2) / Sxx^2)`. The last term widens the band the further `at` sits from the weighted centre of the data, which is how a layoff gap shows up.
- Half-width `t * sqrt(var)`, with `t` the two-sided 80% Student t quantile at `df = max(1, floor(nEff - 2))`: table df 1 3.078, 2 1.886, 3 1.638, 4 1.533, 5 1.476, 6 1.440, 7 1.415, 8 1.397, 9 1.383, 10 1.372, 12 1.356, 15 1.341, 20 1.325, 30 1.310, above 30 1.282 (use the largest tabulated df not above the value).
- `low` clamps at 0.

Constants are `static let` on `LiftTrend` (`windowDays = 84`, `halfLifeDays = 42`, `minPoints = 4`, `noiseFloorFraction = 0.02`) so tests can reference them.

## Tests (`LiftTrendTests`, fixed UTC Gregorian calendar, fixed reference date)

1. Flat: 12 weekly points at 100, predict 1 week ahead: mid within 0.5 of 100, band contains 100, half-width at least the 2% floor and under 5.
2. Rising: 12 weeks at 100 + 1/week, predict 1 week after the last: mid within 1 of the true next value, band contains it.
3. Noisy: rising with deterministic +-4 alternating noise: band wider than test 2's band, and contains the true line value.
4. Sparse: 3 points returns nil; 4 points returns a band. Points older than 84 days do not count toward the 4.
5. Layoff: same rising history, predicted at 1 week after the last point versus 6 weeks after: the 6-week band is wider. All points more than 12 weeks before `at` returns nil.
6. No peeking: adding an observation dated after `at` does not change the result.
7. Per lift: a squat history does not produce a bench prediction (nil for bench).
8. `init(sets:)` path: sets built through `LoadSet` for a matching main-lift name produce the same band as the equivalent observations.
