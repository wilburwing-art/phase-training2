# Brief: user model 4.4 Corrections

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 4.4. "That week was off": the user picks a date range and a fixed reason, it is stored through `UserModelStore`, every fit drops those days, and the belief page lists them with delete.

Skill to load: `swift-codable-added-field-breaks-old-payloads` (only if you add a field to a persisted type; the design below adds none).

## What exists

- `PhaseTraining/Data/UserModel/UserModelStore.swift`: `ModelCorrection` (id, start, end, `CorrectionReason` illness/injury/travel/loggingError), `UserModelStore.corrections` (get/set), `isExcluded(_:)`. Already in backup and erase (1.3). No change to the payload.
- Strength fit (`StrengthRateFit.weeklyTopSets`) and the lift trend (`LiftTrend`, `LiftTrendPredictions.score/freeze`) already take `isExcluded`, and their PlanStore callers pass `store.isExcluded`.
- Missing: `AdherenceModel` takes no exclusion. Nothing writes `corrections`, nothing refits when they change, and no UI exists.

## Design

1. `PhaseTraining/Data/UserModel/AdherenceModel.swift`: add `isExcluded: (Date) -> Bool = { _ in false }` to `init` after `travel:`. A day it covers drops out of the window the same way trip days do (extend `inWindow`). Corrected days count as neither happened nor missed.
2. Pass `isExcluded: { store.isExcluded($0) }` (with `let store = UserModelStore(defaults: defaults)`) at both callers: `PlanStore+Generation.swift:65` and `PlanStore+Belief.swift:12`.
3. `PlanStore+StrengthFit.swift`: `refreshStrengthFit(now:force:)`, with `force: Bool = false`. `force` skips the same-week `fittedAt` gate and cancels an in-flight fit first (`cancelStrengthFit()`), so the new corrections win.
4. New `PhaseTraining/Data/PlanStore+Corrections.swift`:
   - `addCorrection(start:end:reason:now:)`: swap start and end if the user reversed them, append, then `refreshStrengthFit(now:, force: true)`.
   - `removeCorrection(id:now:)`: remove, then the same forced refit.
   - Neither regenerates the plan. The adherence model is rebuilt on the next generate.
5. `BeliefScreenModel`: add `let corrections: [ModelCorrection]` (sorted newest start first), passed in by `beliefScreenModel`. Default the init parameter to `[]` so existing tests compile.
6. `BeliefScreen.swift`: a "CORRECTIONS" section after the lift trends. It holds one line per correction ("Mar 3 to Mar 9 · Illness") with a delete button (accessibility label "Delete correction <range>"). Below the list, a "That week was off" button opens a sheet with start and end `DatePicker`s (`.date`, no later than today), a reason picker over `CorrectionReason.allCases` with display names (Illness, Injury, Travel, Logging error), and Save and Cancel. Save calls `planStore.addCorrection` and rebuilds `model`. Delete calls `removeCorrection` and rebuilds `model`. Empty state: "No weeks excluded. Mark a sick or travel week so the fits skip it." Put the reason display name on `CorrectionReason` as `var label: String`.

## Done

New `PhaseTrainingTests/UserModelCorrectionTests.swift` passes, with these cases:
- Strength: a planted bad week (top sets about 25% low) moves `StrengthRateFit.fit` (fitted `params` or the observations differ). A correction over that week, through a `UserModelStore` on a suite-named `UserDefaults`, restores the observations to those of the clean history without that week.
- Adherence: a run of planned-and-missed days lowers `pooled.rate`. Excluding them restores the clean rate and drops their samples.
- Lift trend: a planted low point changes `LiftTrend.predict`, and excluding it restores the clean value.
- Store: `addCorrection` persists, `removeCorrection` deletes, and a reversed range is stored in order. If a PlanStore fixture is cheap (see `StrengthFitRefreshTests` or similar for the pattern), assert that a forced refit runs within the same training week.
- `BeliefScreenModel` lists the corrections passed in, newest first.

Also run: `AdherenceModelTests`, `StrengthRateFitTests`, `BeliefScreenModelTests`, `UserModelStoreTests`, plus the class that covers `refreshStrengthFit` (grep `refreshStrengthFit` in `PhaseTrainingTests/`).

## Slot

Slot B: iPhone 17 Pro B, UDID `0929A7A4-66C6-454B-873E-F8349E2FD397`, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-B`. Run `xcrun simctl bootstatus <UDID> -b` before the first xcodebuild. This builder runs `xcodegen generate` (it adds new files). Send the full log to a file and grep `failed \(|with [1-9][0-9]* (test )?failure|error:`. Do not commit.
