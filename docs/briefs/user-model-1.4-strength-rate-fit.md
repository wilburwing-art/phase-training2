# Brief: user model 1.4, strength rate fit

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.4.
- Files: `PhaseTraining/Data/UserModel/StrengthRateFit.swift` (new), `PhaseTrainingTests/StrengthRateFitTests.swift` (new). Touch nothing else.
- Skill: none required. Read `PLAN-user-model.md` part 3 and "Gates", `PhaseTraining/Data/FormModel.swift`, `PhaseTraining/Data/UserModel/QualityForm.swift`, `QualityLoad.swift`, `UserModelStore.swift`, `Twin/TwinPrediction.swift` (`TwinInputs.sets`), `StrengthStandards.swift` (`CanonicalLift.matches`, `epley1RM`).
- Do not call or copy `TrainingLoadModel.fit`. Its 3x3 grid fits landed on corners (`PLAN-next-gen.md`, B1a).
- Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` first. This builder runs `xcodegen generate` (new files).
- Done: `StrengthRateFitTests` passes, plus `QualityFormTests` and `UserModelStoreTests` still pass. Do not commit.

## Design

### Inputs

- `sets: [LoadSet]` (callers build these with `TwinInputs.sets`, pounds).
- `loadEvents: [QualityLoadEvent]` from `QualityLoad.build`. Only `minutes[.strength]` is read, as hours (`/ 60`).
- `isExcluded: (Date) -> Bool` (callers pass `UserModelStore.isExcluded`). Default `{ _ in false }`.
- `calendar: Calendar = .current`.

### Observations

`static func weeklyTopSets(sets:isExcluded:calendar:) -> [StrengthObservation]`

- `StrengthObservation { lift: StrengthStandards.CanonicalLift, date: Date, e1RM: Double }`.
- Main lifts: `.bench, .squat, .deadlift, .ohp`. Pull-ups are out (bodyweight sets have no load without body weight).
- Map each set's exercise name with the first main lift whose `matches(name:)` is true; skip unmatched names and sets with weight 0.
- Drop sets on an excluded day. The load of an excluded day stays in the curve (the training still happened); only its e1RM points leave the fit.
- One observation per lift per calendar week (`calendar.dateInterval(of: .weekOfYear, for:)`): the set with the highest e1RM that week, dated at its set's date.

### Model

For candidate time constants (tF, tG), run the `FormModel` recursion over daily strength hours:

```
fitness'  = fitness + (load - fitness) * (1 - exp(-1 / tF))
fatigue'  = fatigue + (load - fatigue) * (1 - exp(-1 / tG))
```

- Start one day before the first load event or first observation, whichever is earlier, with both states at the mean daily strength hours over the first 28 days of the span (0 when none).
- Read fitness F and fatigue G at the START of each observation's day (before that day's load), the same read point as `FormModel`.
- Response, pooled over lifts on a relative scale: `y_i = e1RM_i / mean e1RM of that lift`, `y_i = a_lift + k1 * F_i - k2 * G_i`.
- Given (tF, tG) this is linear: solve least squares for the per-lift intercepts and k1, k2 with k1 >= 0 and k2 >= 0. Two coefficients, so enumerate the four active sets (both free, k1 = 0, k2 = 0, both 0), keep the feasible one with the lowest SSE. Add a ridge of 1e-9 on the normal equations diagonal for stability. Hand-rolled small linear algebra is fine (at most 4 lifts + 2 columns).

### Shrinkage and the estimate

- Grid: 40 log-spaced values of tF in [10, 120] and 40 of tG in [1, 30], keeping only tG < tF.
- Score each grid point:
  `nlp = (n / 2) * ln(SSE / n + 1e-6) + (n0 / 2) * ((ln tF - ln 42)^2 + (ln tG - ln 7)^2) / sigma^2`
  with `n` observations, `n0 = pseudoObservations = 4`, `sigma = 0.5`. The prior term is the pseudo-observation shrink toward `FormParams.prior`.
- Weights `w = exp(-(nlp - min nlp))`, normalized.
- Value: `exp` of the weighted mean of `ln tF` and of `ln tG`. Gain stays `FormParams.prior.gain`.
- Range: 10th and 90th weighted percentiles of each marginal.
- Name these constants as statics on `StrengthRateFit` so tests and the belief page can read them.

### Gate

- `qualifyingWeeks`: calendar weeks with 2+ days whose `minutes[.strength] > 0`.
- `isLearned = qualifyingWeeks >= 8 && observations.count >= 6`.
- Not learned: return `FormParams.prior`, ranges `exp(ln prior ± 1.2816 * sigma)` (the prior's own 80% band), `isLearned == false`. Do not run the grid.

### Result

```swift
struct StrengthRateFitResult: Equatable, Sendable {
    let params: FormParams
    let fitnessDaysRange: ClosedRange<Double>
    let fatigueDaysRange: ClosedRange<Double>
    let isLearned: Bool
    let observations: Int
    let qualifyingWeeks: Int
}
static func fit(sets:loadEvents:isExcluded:calendar:) -> StrengthRateFitResult
```

Also expose `fit(observations:loadEvents:calendar:)` so tests can plant observations directly. Nothing writes the result to `UserModelStore` in this item.

## Tests (`StrengthRateFitTests`)

Synthetic generator inside the test file, deterministic (seeded LCG, no `Double.random`):

- 16 weeks, 3 lift days a week (Mon, Wed, Fri), session length varying by a 4-week block (for example 50, 65, 80, 35 minutes across the block, with a few minutes of seeded jitter). The variation is what makes the constants identifiable.
- Strength load events built from those minutes.
- Truth: planted tF and tG away from the prior (for example tF = 25, tG = 3.5), k1 and k2 positive. e1RM per lift = base_lift * (1 + k1*F - k2*G) on each lift day, using the same recursion, plus seeded noise of about 0.3% of e1RM. Bench Mon, squat Wed, deadlift Fri, ohp Mon, so each week yields 4 observations; feed them as `LoadSet`s so `weeklyTopSets` is exercised.

Cases:
1. 16 weeks: fitted fitnessDays and fatigueDays each within 20% of the planted values; `isLearned`; both ranges contain the fitted value.
2. 4 weeks of the same generator: `params == .prior`, `isLearned == false`.
3. Excluded range: corrupt two weeks of e1RM (drop them 25%), pass an `isExcluded` that covers those weeks; the fit matches the uncorrupted fit within 5%, and `observations` drops by the excluded count. Also assert the corrupted fit without exclusion differs (so the test can fail).
4. `weeklyTopSets`: picks the heaviest e1RM per lift per week, skips weight-0 sets, pull-ups, and disqualified names ("Romanian Deadlift", "Incline Bench Press").
5. Gate edges: 8 qualifying weeks with 5 observations is not learned; 8 weeks with 6 is.

If case 1 misses 20% with these planted values, report the fitted numbers and the posterior range before changing anything. Do not widen the 20%, do not tune `n0` or `sigma` to pass, and do not move the planted values onto the prior. A conservative fix inside the design (more load variation in the generator, observation read point) is fine; record it.

## Report

One final report: files changed, the exact test command and pass counts per class, fitted vs planted numbers for case 1, decisions on anything the brief left open.
