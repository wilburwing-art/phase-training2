# Brief: user model 1.6, frozen lift-trend predictions and scoring

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.6.
- Files to touch:
  - `PhaseTraining/Data/UserModel/LiftTrendScorecard.swift` (new): the pure freeze, score and scorecard logic.
  - `PhaseTraining/Data/PlanStore+LiftTrend.swift` (new): the PlanStore wiring method.
  - `PhaseTraining/Data/UserModel/LiftTrend.swift`: add `slopePerDay` to `LiftTrendBand`.
  - `PhaseTraining/Data/UserModel/UserModelStore.swift`: add `slopePerDay: Double?` to `FrozenLiftPrediction`, a computed `trendValue`, and fix the `scoredAt` comment.
  - `PhaseTraining/Data/PlanStore.swift`: one call in `refreshForCurrentWeek`.
  - `PhaseTraining/Data/PlanStore+DayOutcomes.swift`: one call at the end of `recordOutcome`.
  - `PhaseTrainingTests/LiftTrendScorecardTests.swift` (new).
  Touch nothing else.
- Skills to load: `swift-codable-added-field-breaks-old-payloads`, `phase-training-planstore-mutation-seams-and-week-caps`. Read `PLAN-user-model.md` part 4 and "Gates", `StrengthRateFit.weeklyTopSets` and `mainLifts`, `LiftTrend.swift`, `UserModelStore.swift`, `Twin/TwinPrediction.swift` (`TwinInputs.sets`, `TwinScorecard`, the shape to mirror).
- Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` first. This builder runs `xcodegen generate` (new files).
- Done: `LiftTrendScorecardTests`, `LiftTrendTests`, `UserModelStoreTests`, `BackupManagerTests`, `BackupCoordinatorTests`, `CloudBackupTests`, `PlanStoreRefreshTests` pass (the new field rides in a backed-up payload). Do not commit.

## Design

### Why the hook sits in `refreshForCurrentWeek`, not inside `captureRolloverIfNeeded`

`captureRolloverIfNeeded` also runs from `PlanStore.init`, where `sessionStore` and `importedSetsProvider` are not wired yet (RootTabView `.task` sets them after first render), and it only fires once per week because `pastPlans` makes it idempotent. A freeze hung there would run on an empty history and never again that week. So the freeze is idempotent on its own (one prediction per lift per training week) and runs from the foreground hook, right after `captureRolloverIfNeeded`. The wiring method returns early when `sessionStore == nil`, so a launch where scenePhase fires before `.task` freezes nothing and the next foreground freezes.

### Horizon: score the frozen line at the logged date

The trend's whole advantage over last value is its slope. A mid read at the freeze date and compared with a set logged four days later throws that away. So the frozen record keeps the line's slope, and the trend value scored is `mid + slopePerDay * days(scoredAt - frozenAt)`. The line is fixed at freeze time; nothing logged after `frozenAt` shaped it. Last value is scored as-is.

### Model changes

- `LiftTrendBand` gains `let slopePerDay: Double` (the fitted `slope`, already in e1RM per day since x is in days). Fill it in `predict`.
- `FrozenLiftPrediction` gains `var slopePerDay: Double?` (nil on payloads written before 1.6, read as 0), added to the memberwise init with default nil. Decode must not fail on a payload without the key: add it as an optional so synthesized Codable uses `decodeIfPresent`. Add `var trendValue: Double?` = nil when `scoredAt` is nil, else `mid + (slopePerDay ?? 0) * scoredAt.timeIntervalSince(frozenAt) / 86_400`.
- `scoredAt` comment: "Date of the logged set the prediction was scored against. Nil until scored."

### `LiftTrendScorecard.swift` (pure, no UserDefaults)

```swift
enum LiftTrendPredictions {
    /// Fill `actual` and `scoredAt` on every open prediction whose lift has a
    /// set dated after `frozenAt` on a non-excluded day. Actual = the highest
    /// e1RM among that lift's sets on the first such calendar day; scoredAt =
    /// the date of that top set. Scored predictions are returned unchanged.
    static func score(_ predictions: [FrozenLiftPrediction], sets: [LoadSet],
                      isExcluded: (Date) -> Bool, calendar: Calendar) -> [FrozenLiftPrediction]

    /// Drop every open prediction frozen in an earlier training week than
    /// `now`, then for each `StrengthRateFit.mainLifts` lift with no prediction
    /// (open or scored) frozen in `now`'s training week, freeze one from
    /// `LiftTrend(sets:isExcluded:calendar:).predict(lift:at: now)`.
    /// lastValue = e1RM of the latest `weeklyTopSets` observation for the lift
    /// dated <= now. Skip the lift when predict returns nil or there is no
    /// last value.
    static func freeze(_ predictions: [FrozenLiftPrediction], sets: [LoadSet], now: Date,
                       isExcluded: (Date) -> Bool, calendar: Calendar) -> [FrozenLiftPrediction]
}

struct LiftTrendScorecard: Equatable, Sendable {
    static let requiredPairs = 30
    let pairs: Int
    let trendMAE: Double
    let lastValueMAE: Double
    /// pairs >= requiredPairs and trendMAE < lastValueMAE.
    let passes: Bool
    /// Scored predictions only; `lift` nil pools every lift. The chart gate
    /// (PLAN-user-model.md "Gates") is per lift.
    static func from(_ predictions: [FrozenLiftPrediction],
                     lift: StrengthStandards.CanonicalLift? = nil) -> LiftTrendScorecard
}
```

Notes:
- Lift matching and e1RM come from the same code `weeklyTopSets` uses (`mainLifts.first { $0.matches(name:) }`, `LoadSet.e1RM`, weight > 0). If that requires a small `static` helper in `StrengthRateFit` to avoid copying the match, add it there and use it from both; that file is then in scope.
- "Training week" here is `calendar.dateInterval(of: .weekOfYear, for:)`, the same week `weeklyTopSets` uses. Do not use `startOfTrainingWeek()` in the pure file.
- Dropping stale open predictions keeps every pair's horizon to about one week and keeps the list from carrying a prediction that would be scored months later. Scored predictions are kept; no trimming (about 200 a year).
- Zero pairs: `pairs 0, trendMAE 0, lastValueMAE 0, passes false`.

### `PlanStore+LiftTrend.swift`

```swift
extension PlanStore {
    /// 1.6: score open lift-trend predictions against logged sets, then
    /// (when `freeze`) freeze this week's. No-op until `sessionStore` is wired.
    func refreshLiftTrendPredictions(now: Date = Date(), freeze: Bool)
}
```
Sets: `TwinInputs.sets(from: sessionStore.savedSessions) + TwinInputs.sets(from: importedSetsProvider())`. Store: `UserModelStore(defaults: defaults)`, `isExcluded: { store.isExcluded($0) }`, `calendar: .current`. Score first, then freeze when asked. Write `store.predictions` only when the result differs.

Callers:
- `refreshForCurrentWeek`: `refreshLiftTrendPredictions(now: today, freeze: true)` right after `captureRolloverIfNeeded(today:)`.
- `recordOutcome`: `refreshLiftTrendPredictions(now: now, freeze: false)` after `insertOutcome`. The saved session is already in `sessionStore.savedSessions` when `onSessionSaved` fires; check that in `SessionStore` (lines near 543 and 613) and, if not, add the saved session's sets explicitly.

### Tests: `LiftTrendScorecardTests`

Build `LoadSet` fixtures directly (exercise "Back Squat" or whatever `CanonicalLift.squat.matches` accepts; check `StrengthStandards`). Fixed `Calendar(identifier: .gregorian)` with UTC time zone. Cases:
1. Freeze on 8 weeks of a rising squat freezes one squat prediction with `slopePerDay > 0`, `lastValue` = last top set, and none for lifts with no history.
2. Freeze twice in the same week adds nothing the second time.
3. Freeze in a later week drops the earlier week's open prediction and keeps a scored one.
4. Score: a set after `frozenAt` fills `actual` with that day's top e1RM and `scoredAt` with its date; a set on an excluded day is skipped; sets dated before `frozenAt` never score.
5. No peeking: freezing with sets after `now` present gives the same prediction as freezing without them.
6. Scorecard: 30 pairs where the trend is closer passes; 29 pairs does not; trend worse does not; per-lift filter counts only that lift; `trendValue` uses the slope.
7. Codable: a `FrozenLiftPrediction` JSON without `slopePerDay` decodes (secondsSince1970 dates, as the store writes).
8. Wiring: a `PlanStore` on a suite `UserDefaults` with a `SessionStore` holding the history; `refreshLiftTrendPredictions(now:freeze: true)` writes to `pt_lift_trend_predictions`; with `sessionStore` nil it writes nothing. Follow how `PlanStoreRefreshTests` builds its stores.

Report: files changed, each class with pass/fail counts, anything decided that this brief left open.
