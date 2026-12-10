# Brief: user model 1.9, write the strength fit at rollover

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 1.9.

## Problem

`StrengthRateFit.fit` has no caller and `UserModelStore.fit` is never written.
`PLAN-user-model.md` (data sources table) says the strength constants update
weekly at plan rollover.

## Design

1. `PhaseTraining/Data/UserModel/UserModelStore.swift`: add to `UserModelFit`
   two optional fields, `strengthFitnessDaysRange: ClosedRange<Double>?` and
   `strengthFatigueDaysRange: ClosedRange<Double>?`. Optionals with synthesized
   Codable decode a payload that lacks them (load skill
   `swift-codable-added-field-breaks-old-payloads` and confirm). Give the
   struct a memberwise-compatible init so existing callers
   (`UserModelStoreTests`, `BackupManagerTests`) still compile; default the new
   params to nil.
2. New `PhaseTraining/Data/PlanStore+StrengthFit.swift`, modelled on
   `PlanStore+LiftTrend.swift`:
   - `func refreshStrengthFit(now: Date = Date())`.
   - No-op when `sessionStore` is nil.
   - No-op when the stored fit's `fittedAt` falls in the same training week as
     `now` (`startOfTrainingWeek()`). That is the "second rollover in the same
     week does not refit" rule.
   - sets: `TwinInputs.sets(from: sessionStore.savedSessions) +
     TwinInputs.sets(from: importedSetsProvider())` (same as 1.6).
   - load: `QualityLoad.build(sessions: sessionStore.savedSessions,
     importedWorkouts: importedWorkoutsProvider(), sportLogs:
     sportLogStore?.entries ?? [], now: now)`.
   - Add `var importedWorkoutsProvider: () -> [ImportedWorkout]` on `PlanStore`
     next to `importedSetsProvider` (`PlanStore.swift:172`), default
     `{ UserDatabase.defaultStore().recentImportedWorkouts(within: FormModel.windowDays) }`.
     Check that `SportLogStore` exposes `entries` (it is read as
     `sportLog.entries` in `PhaseTrainingApp.swift:855`).
   - `StrengthRateFit.fit(sets:loadEvents:isExcluded: { store.isExcluded($0) })`,
     then write `UserModelFit(fittedAt: now, strength: result.params,
     strengthIsLearned: result.isLearned, strengthFitnessDaysRange:
     result.fitnessDaysRange, strengthFatigueDaysRange: result.fatigueDaysRange)`.
     A below-gate result still writes (prior, `isLearned == false`) so the
     belief page can show "default".
3. Call site: `PlanStore.refreshForCurrentWeek` (`PlanStore.swift:~784`), right
   after `refreshLiftTrendPredictions(now: today, freeze: true)`. That is where
   1.6 hooks the weekly freeze; `captureRolloverIfNeeded` also runs from `init`
   before `sessionStore` is wired, so hooking inside it would be a no-op there.
   Update the doc comment on the new function to say this.

## Files to touch

- `PhaseTraining/Data/UserModel/UserModelStore.swift`
- `PhaseTraining/Data/PlanStore.swift` (provider var + one call line)
- `PhaseTraining/Data/PlanStore+StrengthFit.swift` (new)
- `PhaseTrainingTests/StrengthFitRolloverTests.swift` (new)
- `PhaseTrainingTests/UserModelStoreTests.swift` only if a test for old-payload
  decode of the new fields belongs there (add one: a JSON payload without the
  two range keys decodes with nil ranges).

This builder runs `xcodegen generate` (two new Swift files).

## Tests: `StrengthFitRolloverTests`

Use the `wiredStore` pattern in `LiftTrendScorecardTests.swift:282`, with a
suite-scoped `UserDefaults`, `importedSetsProvider = { [] }`,
`importedWorkoutsProvider = { [] }`.
- nil `sessionStore`: `refreshStrengthFit` writes nothing.
- wired, with sessions: writes a fit; `fittedAt == now`; ranges non-nil and
  contain the params.
- second call later in the same training week (with more sessions added) leaves
  the stored fit unchanged (same `fittedAt`).
- a call in the next training week refits (new `fittedAt`).
- `refreshForCurrentWeek` on an onboarded memory writes the fit (proves the
  call site). If building an onboarded `TrainingMemory` is heavy, find how
  existing tests call `refreshForCurrentWeek` (`grep -rn refreshForCurrentWeek
  PhaseTrainingTests`) and copy that setup.

## Done

All pass, full log to a file, grep per CLAUDE.md:
`StrengthFitRolloverTests`, `UserModelStoreTests`, `BackupManagerTests`.

## Slot

Slot A: `-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2'`
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
Do not commit.
