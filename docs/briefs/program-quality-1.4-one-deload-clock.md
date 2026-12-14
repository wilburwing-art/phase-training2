# Brief: program quality 1.4, one deload clock

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 1.4.
Builder: builder-heavy. Slot A (iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`). Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. This builder runs `xcodegen generate` if it adds a file.

Load first: `phase-training-season-generator-engine-pitfalls`,
`phase-training-generator-invariant-metamorphic-test`,
`swift-codable-added-field-breaks-old-payloads` (only if you add a stored field).

## Problem (measured 2026-12-13)

Two deload clocks run side by side.

1. Planner arc: `PlanArc.signal` from kept weeks, stored as `WeekOverrides.arcDeload`,
   read as `PlanStore.isArcDeloadWeek` (`PlanStore+Generation.swift:34`). Planner cuts
   every lift day's sets to 70% with `Planner.scaleForDeload` (`Planner.swift:517`,
   applied at `:199` and in `rebuildLift` `:942`).
2. Season engine: `MesocycleProgression.status` from `weeksInCurrentPhase` and
   `cycleLength(for:)` (4, 4, 6, 4, 0). `SportSeasonGenerator.cycleStatus`
   (`SportSeasonGenerator.swift:726`) drives the engine's own 70% cut (`:482`), the
   deload seed (`:129`), skipRecency (`:138`), the anchor block seed (`:142-144`), the
   ramp week (`:383`), and `WorkoutGenerator.swift:219` (closest-to-last-week pick).
   `SeasonPhaseBadge.mesoStatus` (`Components/SeasonPhaseBadge.swift:193`) shows it.

They disagree on which week is light, and when both fire on one week an engine
session is cut twice (0.7 x 0.7).

## Design

### A. The arc position, one type

In `Data/MesocycleProgression.swift` (keep the file and enum name) add:

```swift
enum ArcPosition: Equatable {
    case build(week: Int, deloadNext: Bool)   // week is 1-indexed in the build streak
    case deload
}
```

Rewrite `status` as
`status(phase: SeasonPhase, arc: ArcPosition?, daysUntilPeak: Int?) -> Status`:
- Keep the event-prep peak / taper / taper-next branch exactly as now (days <= 0,
  <= 7, <= 14), checked first.
- `arc == nil` gives `.offCycle` (badge "", detail `phase.subtitle`).
- `.deload` gives `.deload`, badge "DELOAD WK", same detail copy as now, `weekOfCycle` nil.
- `.build(week, deloadNext: true)` gives `.deloadNextWeek`, badge "DELOAD NEXT",
  detail "Week \(week) of the build. Deload starts in one week, so push the top sets."
- `.build(week, false)` gives `.build`, badge "BUILD W\(week)",
  detail "Week \(week) of the build. \(phase.subtitle)".
- `weekOfCycle` = the build week for build states.
- Maintenance is no longer special: the arc is the only answer in every phase.
Delete `cycleLength(for:)`. `grep -rn "cycleLength" PhaseTraining` must print nothing.

### B. Where the arc position comes from

- `PlanStore`: new `func arcPosition(today: Date = Date()) -> ArcPosition?`.
  nil when `sessionStore` is nil (same degradation as `planArcSignal`).
  `.deload` when `isArcDeloadWeek`. Otherwise `.build(week:, deloadNext:)` with
  week = `PlanArc.consecutiveBuildWeeks(...)` (through last week) + 1, and
  deloadNext = week 1 of `PlanArc.project(...)` (the week after this one) is a deload.
  Read `PlanArc.project`'s signature before calling; reuse the arguments
  `planArcSignal` already gathers.
- `GeneratorContext`: add `var arcPosition: MesocycleProgression.ArcPosition? = nil`
  (Equatable already; not Codable unless the struct is; check).
- `PlanStore.generate` (`PlanStore+Generation.swift:48`): the arc decision at `:57-61`
  must run before `buildGeneratorContext`, so the context carries this week's answer.
  Set `context.arcPosition` inside `buildGeneratorContext` from `arcPosition(today:)`
  so every caller of `buildGeneratorContext` (rebuildLift paths in `PlanStore.swift`,
  `PlanStore+EditOverrides.swift`, `PlanStore+LLMRefinement.swift`) gets it.
- `AthleteState`: add `var arc: MesocycleProgression.ArcPosition? = nil`.
  `WorkoutGenerator.athlete()` (`WorkoutGenerator.swift:126`) sets it from `context.arcPosition`.
- `cycleStatus(athlete)` becomes `MesocycleProgression.status(phase: athlete.season,
  arc: athlete.arc, daysUntilPeak: ...)`. `weekNumber` stays for seeds only.
- Anchor block seed (`:142-144`): replace `cycleLength` with
  `PlanArc.buildWeeksBeforeDeload + 1` (4). Anchor picks then do not change for any
  phase except in-season, where the block was 6; that is accepted.

### C. One cut, not two

The engine keeps its own cut (it spares protocol `fixedSets` rows and runs after the
fit). `Planner.scaleForDeload` must not cut an engine session the engine already cut.
Add `var deloadScaled: Bool = false` to `GeneratedWorkout` (decode with
`decodeIfPresent`, default false; it has a custom `init(from:)` in `WeekPlan.swift`).
The engine sets it true when it applied the cut. `scaleForDeload` skips workouts with
it true and sets it true on the ones it cuts (so a second call is a no-op).

### D. Badge

`SeasonPhaseBadge.mesoStatus` calls the new `status` with
`planStore.arcPosition()`. If the badge has no `PlanStore` in scope, add it as an
`@EnvironmentObject` only if `PlanStore` is already injected at the root (check
`PhaseTrainingApp.swift`); otherwise pass the position in as a parameter from the
call sites. `weekLabel` (`:228`) keeps falling back to `weeksInCurrentPhase`.
Update the stale comments in `PhaseRule.swift:11,134,251`, `AthleteState.swift:69`,
`SportSeasonModels.swift:88`, and the header of `MesocycleProgression.swift`.

## Tests

- Rewrite `MesocycleProgressionTests`: delete the cycle-length cases; cover nil arc,
  `.deload`, build with and without deloadNext, maintenance with an arc deload (now
  `.deload`), and the event-prep peak / taper / taper-next cases unchanged.
- `SeasonFidelityTest:123-132`, `SeasonInvariantTests:369`, `SportProfileTests:158`:
  stop deriving deload from `weekNumber`; set `athlete.arc` explicitly (a 4-week sweep
  is build 1, 2, 3 with deloadNext on 3, then `.deload`).
- New cases (put them in `ArcDeloadWeekTests`, or a new `DeloadClockTests` if that
  class has no store fixture to reuse):
  1. An arc deload week on an engine sport (ski, off-season) gives lift sets at 70% of
     the same week built without the arc deload, not 49%.
  2. An off-season week where `weeksInCurrentPhase` is 4 and the arc says build has no
     set cut (the old clock no longer fires).
  3. `scaleForDeload` twice on one plan equals once.
  4. An old `GeneratedWorkout` payload with no `deloadScaled` key decodes.

Done when all of these pass on slot A, each run alone, log to a file, grep per CLAUDE.md:
`MesocycleProgressionTests`, `SeasonInvariantTests`, `GeneratorWeekInvariantTests`,
`SeasonFidelityTest`, `ArcDeloadWeekTests` (plus `DeloadClockTests` if created),
`SportProfileTests`, `PlanStoreLLMRefinementTests`, `TestWeekPlannerTests`,
and `grep -rn "cycleLength" PhaseTraining` prints nothing.

Do not commit. Final report: files changed, each class with pass/fail counts, decisions
on anything this brief left open, anything found outside scope.
