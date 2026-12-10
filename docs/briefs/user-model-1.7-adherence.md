# Brief: user model 1.7, adherence model

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.7.
- Files to touch:
  - `PhaseTraining/Data/UserModel/AdherenceModel.swift` (new): the pure model.
  - `PhaseTrainingTests/AdherenceModelTests.swift` (new).
  Touch nothing else. No PlanStore wiring, no persistence: 2.1 (placement pass) and 4.2 (belief page) are the readers and build it where they need it.
- Skills to load: `phase-training-behavior-signal-inventory`. Read `PLAN-user-model.md` part 5 and "Gates", `SessionLikelihood.swift` (the engine this mirrors: window, prior, shrinkage, sample dedupe, reason wording), `PlanArc.swift` (`consecutiveBuildWeeks`, `bestByWeek`), `PlanHistory.swift` (`WeekPlanSnapshot`), `DayOutcome.swift` (`plannedMinutes`, `targetMinutes`), `MissedWorkoutEntry.swift`, `WeekPlan.swift` (`DayPlan.durationMinutes`, `GeneratedWorkout.estimatedMinutes`).
- Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` first. This builder runs `xcodegen generate` (new files).
- Done: `AdherenceModelTests` and `SessionLikelihoodTests` pass (the second guards that nothing in the engine moved). Do not commit.

## Design

### Samples

One sample per planned lift or sport day in the window, exactly as `SessionLikelihoodEngine.estimate` counts them: window is `SessionLikelihoodEngine.windowDays` (90) days before the start of `now`'s day, today and later excluded; a date with a `DayOutcome` whose `plannedDayKind` is lift or sport counts as happened, even if the missed log also has it; a `MissedWorkoutEntry` date with no such outcome counts as missed. Other day kinds are skipped. Each sample carries:

- `kind`: the outcome's `plannedDayKind`, or the missed entry's `plannedKind`. On two missed entries for one date, take the earliest `loggedAt`.
- `minutes` (planned length), first non-nil of:
  1. the snapshot day for that date (`PlanArc.bestByWeek(snapshots)`, the snapshot whose week holds the date, its `plan.days` entry on the same start-of-day): `durationMinutes`, then `generatedWorkout?.estimatedMinutes`;
  2. for a happened sample, the outcome's `plannedMinutes`, then `targetMinutes`;
  3. `defaultMinutes` (the caller passes `TrainingMemory.sessionMinutes`).
  Snapshots come first so happened and missed days are measured the same way; the missed log holds no length at all.
- `blockWeek`: `PlanArc.consecutiveBuildWeeks(snapshots:sessions:currentWeekStart:calendar:)` for the Monday of the sample's week, plus 1, capped at `blockWeekCap = 4`. So 1 is the first week after a break or deload, 4 is the week PlanArc would deload. Compute it once per distinct week, not per sample.

### Buckets

```swift
enum LengthBucket: Int, CaseIterable, Hashable { case short, medium, long }
// short: < 45, medium: 45...70, long: > 70
static func bucket(minutes: Int) -> LengthBucket
```

### Rates

- Pooled: `(h + priorHappened) / (h + m + priorHappened + priorMissed)` over all samples, with `SessionLikelihoodEngine.Params` (default `.defaults`, 8 and 1.5).
- Every other rate is shrunk toward pooled with `params.weekdayShrink` (12) pseudo-days: `(h + k * pooled) / (h + m + k)`. A cell with no samples reads exactly pooled.
- Cells: `Slot(weekday, length, kind)`; block week 1...4; weekday alone (all lengths and kinds; 1.8's fleet replay scores this against the planted per-weekday rates).

### Gate and `weakSlots()`

The gate in `PLAN-user-model.md`: a slot is weak when it has `minSamples = 6`+ samples and its shrunk rate sits `weakMargin = 0.15`+ under pooled. Use the shrunk rate: it is what 2.1 will read, and it makes the gate stricter, not looser. Compare with a small epsilon so exactly 15 points counts. Sorted by gap descending, then weekday, length, kind for determinism.

Each weak slot carries one plain reason in the engine's voice, for example: `"Long lift days on Thu: 1 of 7 happened in the last 90 days, against 22 of 26 overall."` Use `Weekday.short`, the bucket's words ("Short" under 45 min, "Mid-length" 45 to 70, "Long" over 70) and the kind ("lift", "sport").

### Public surface

```swift
struct AdherenceModel: Equatable {
    enum LengthBucket ...
    struct Slot: Hashable { var weekday: Weekday; var length: LengthBucket; var kind: DayKind }
    struct Rate: Equatable { var happened: Int; var missed: Int; var rate: Double; var samples: Int { happened + missed } }
    struct WeakSlot: Equatable { var slot: Slot; var rate: Rate; var gap: Double; var reason: String }

    static let minSamples = 6
    static let weakMargin = 0.15
    static let blockWeekCap = 4

    let pooled: Rate                 // rate = the Beta-prior pooled rate
    let slots: [Slot: Rate]          // only cells with samples
    let blockWeeks: [Int: Rate]      // only weeks with samples
    let weekdays: [Weekday: Rate]    // only weekdays with samples

    init(history: SessionLikelihoodEngine.History,
         snapshots: [WeekPlanSnapshot],
         sessions: [SavedSession],
         defaultMinutes: Int,
         now: Date,
         calendar: Calendar = .current,
         params: SessionLikelihoodEngine.Params = .defaults)

    func rate(for slot: Slot) -> Double        // pooled when the cell is empty
    func rate(blockWeek: Int) -> Double        // input clamped to 1...blockWeekCap
    func rate(weekday: Weekday) -> Double
    func weakSlots() -> [WeakSlot]
}
```

Pure and deterministic: no `Date()`, no `Calendar.current` inside except as a defaulted parameter, no UserDefaults. File header comment in the style of `SessionLikelihood.swift`: what it is, the rules in a few numbered lines, who reads it (2.1, 4.2).

### Tests (`AdherenceModelTests`, fixed `now` and a fixed Gregorian calendar with a set time zone)

1. Empty history: pooled = 8 / 9.5, `slots` empty, `weakSlots()` empty, `rate(for:)` of any slot = pooled.
2. Window and dedupe: a day both in outcomes and missed counts happened once; days older than 90 and today/future are ignored; rest and event days are ignored.
3. Length source precedence: snapshot `durationMinutes` beats `estimatedMinutes` beats outcome `plannedMinutes` beats `targetMinutes` beats `defaultMinutes`; a missed day with no snapshot falls to `defaultMinutes`.
4. Bucket edges: 44 short, 45 medium, 70 medium, 71 long.
5. Shrinkage arithmetic on one hand-computed cell.
6. Weak gate: a Thursday long-lift cell at 0 of 6 with a strong pooled rate is weak and its reason names Thu, Long, lift and the counts; the same cell at 0 of 5 is not (sample floor); a cell 6+ samples but under 15 points below pooled is not.
7. Block week: build snapshots plus sessions so PlanArc reports a 3-week streak before a week, and check samples in that week land in block week 4 (and the cap holds with a longer streak); a week after a gap is block week 1.
8. Weekday marginal: pools across lengths and kinds.
9. Ordering of `weakSlots()` by gap, then weekday.
