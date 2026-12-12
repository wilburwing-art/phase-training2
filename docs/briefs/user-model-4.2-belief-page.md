# Brief: user model 4.2, belief page (form, recovery, adherence)

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 4.2. Spec: `PLAN-user-model.md` part 8 and Gates.

Load skills: `app-part-by-part-critique` (for the screen layout), `swift-codable-added-field-breaks-old-payloads` only if you find yourself touching a Codable payload (you should not: this brief adds no persisted field).

Slot B: iPhone 17 Pro B, UDID 0929A7A4-66C6-454B-873E-F8349E2FD397, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-B`. Run `xcrun simctl bootstatus 0929A7A4-66C6-454B-873E-F8349E2FD397 -b` before the first xcodebuild. You run `xcodegen generate` (new Swift files). Do not commit.

## Files to touch

1. `PhaseTraining/Data/UserModel/AdherenceModel.swift`: add `let lengths: [LengthBucket: Rate]` (only buckets with samples), built with the existing `shrunk` helper keyed on `Self.bucket(minutes: s.minutes)`, plus `func rate(length: LengthBucket) -> Double` (pooled when empty). Mention it in the header comment. No other behavior change.
2. `PhaseTraining/Data/UserModel/StrengthRateFit.swift`: make `priorBand(_:)` internal (drop `private`) so the page can show the prior's range.
3. `PhaseTraining/Data/PlanStore+StrengthFit.swift`: pull the input gathering in `refreshStrengthFit` (cutoff, sets, `weeklyTopSets`, `QualityLoad.build`) into `func strengthFitInputs(now: Date) -> (observations: [StrengthObservation], loadEvents: [QualityLoadEvent])?` (nil when `sessionStore` is nil). `refreshStrengthFit` calls it; its behavior stays the same.
4. New `PhaseTraining/Data/UserModel/BeliefScreenModel.swift` (PURE, Equatable, no SwiftUI):

```swift
struct BeliefScreenModel: Equatable {
    enum Source: Equatable { case learned, defaultPrior }
    struct FormRow: Equatable {
        let quality: Quality
        let value: Double?        // nil: no load for this quality in the 120-day window
        let source: Source        // .learned only for strength when fit.strengthIsLearned
        let loadDays: Int         // days in loadEvents with minutes[quality] > 0
        var word: String          // value < 0.45 "Tired", > 0.55 "Fresh", else "Neutral"; nil value "No logged load"
    }
    struct Recovery: Equatable {
        let fitnessDays: Double
        let fatigueDays: Double
        let fitnessRange: ClosedRange<Double>?
        let fatigueRange: ClosedRange<Double>?
        let isLearned: Bool
        let observations: Int     // main-lift weekly top sets now (StrengthRateFit.weeklyTopSets count)
        let qualifyingWeeks: Int  // StrengthRateFit.qualifyingWeeks(loadEvents:)
        var detail: String        // see below
    }
    enum AdherenceStatus: Equatable { case kept, faded, tooFew }
    struct AdherenceRow: Equatable {
        let label: String         // weekday: Weekday.short; length: "Short (under 45 min)", "Mid-length (45 to 70 min)", "Long (over 70 min)"
        let rate: AdherenceModel.Rate
        let status: AdherenceStatus
        let reason: String
    }
    let form: [FormRow]                // always three, Quality.allCases order
    let recovery: Recovery
    let pooled: AdherenceModel.Rate
    let weekdays: [AdherenceRow]       // Monday first, only weekdays with samples
    let lengths: [AdherenceRow]        // short, medium, long, only buckets with samples
    let weakSlots: [AdherenceModel.WeakSlot]  // adherence.weakSlots(), reasons as the model writes them
    var isColdStart: Bool              // every form value nil and pooled.samples == 0

    init(loadEvents: [QualityLoadEvent], fit: UserModelFit?, observations: Int,
         qualifyingWeeks: Int, adherence: AdherenceModel, now: Date, calendar: Calendar = .current)
}
```

Rules:
- Form: `QualityForm.form(events:at:params:calendar:)` with `params = [.strength: fit.strength]` only when `fit?.strengthIsLearned == true` and `fit?.strength != nil`, else `[:]`.
- Recovery learned (`fit?.strengthIsLearned == true`, `strength` non-nil): fit's days and stored ranges (ranges may be nil on pre-1.9 payloads: keep nil). Otherwise `FormParams.prior` days with `StrengthRateFit.priorBand` ranges, `isLearned false`. `detail` learned: "Learned from \(observations) top sets over \(qualifyingWeeks) weeks." Default: "Default until \(StrengthRateFit.minQualifyingWeeks) weeks with \(StrengthRateFit.minStrengthDaysPerWeek)+ lift days and \(StrengthRateFit.minObservations) main-lift top sets. So far: \(qualifyingWeeks) weeks, \(observations) top sets."
- Adherence status per row: `samples < AdherenceModel.minSamples` is `.tooFew`; else `pooled.rate - rate.rate >= AdherenceModel.weakMargin - 1e-9` is `.faded`; else `.kept`. Reason: "\(happened) of \(samples) planned days happened in the last \(SessionLikelihoodEngine.windowDays) days, against \(pooled.happened) of \(pooled.samples) overall." For `.tooFew` append " Too few days to tell yet."

5. New `PhaseTraining/Data/PlanStore+Belief.swift`: `func beliefScreenModel(memory: TrainingMemory, now: Date = Date()) -> BeliefScreenModel`. Uses `strengthFitInputs(now:)` (empty arrays when nil), `UserModelStore(defaults: defaults).fit`, `StrengthRateFit.qualifyingWeeks`, and an `AdherenceModel` built exactly as `PlanStore+Generation.swift:65` builds it (`sessionLikelihoodHistory()`, `overrides.events`, `pastPlans`, `sessionStore?.savedSessions ?? []`, `memory.sessionMinutes`).
6. `PhaseTraining/Screens/Progress/BeliefScreen.swift`: keep the chrome and intro line. Read `@EnvironmentObject planStore: PlanStore` and `memoryStore: MemoryStore`; compute the model once in `.task` into `@State` (nil shows a `ProgressView`). Three sections with the `.micro` ink3 headers used on Progress (`ProgressRecoverySection.swift`): "FORM" (one row per quality: name, word, "learned" or "default" tag, "\(loadDays) days of load"), "RECOVERY SPEED" (fitness days and fatigue days as whole days, each with its range "27 to 46 days" when present, then `detail`), "WHEN YOU TRAIN" (pooled "x of y planned days kept", weekday rows, length rows, each with a status tag Kept / Fades / Too few and its reason; then weak slots under "Slots the planner moves work away from" with their reasons, hidden when empty). Cold start shows one line per section instead ("No logged training yet" style), no empty cards. Rows on `Color.surface` cards like Progress. Each row is one accessibility element (`.accessibilityElement(children: .combine)`). Identifiers: `belief-form-<quality>`, `belief-recovery`, `belief-weekday-<short>`, `belief-length-<bucket>`. No charts in this item (4.3 owns the chart).

## Done

- New `PhaseTrainingTests/BeliefScreenModelTests.swift` passes, with at least: cold start (no events, nil fit, empty adherence: three nil form rows all `.defaultPrior`, recovery 42/7 with prior band and the "So far: 0 weeks, 0 top sets" detail, no weekday or length rows, `isColdStart`); learned (strength and aerobic load, fit learned with strength 35/9 and stored ranges: strength `.learned`, aerobic and tissue `.defaultPrior`, recovery shows 35/9 and the stored ranges); fit present but not learned reads default; a learned fit with nil ranges keeps nil; adherence with a faded weekday, a kept weekday and a too-few weekday, plus length rows. Build the AdherenceModel in tests the way `AdherenceModelTests.model(...)` does (copy its fixture helpers, Denver calendar).
- `AdherenceModelTests` still passes, plus one new test for `lengths` (counts per bucket and the shrunk rate).
- `StrengthRateFitTests` still passes.
- Report: files changed, each class run with pass/fail counts, decisions on anything this brief left open.
