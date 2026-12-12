# Brief: user-model 2.30, delete the consolidation path

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.30. Phase 0
"Consolidation" answered A on 2026-12-11. No screen has offered "Consolidate"
since 2.3, so the code below is unreachable from the UI. Delete it.

Skill to load: `phase-training-planstore-mutation-seams-and-week-caps` (it
documents the per-week cap plumbing you are removing, so you find every site).

## Delete

App code:
- `PhaseTraining/Data/PlanStore.swift`: `consolidateWeek`,
  `consolidateWeekDetailed`, `enum ConsolidationDecline`,
  `weeklyConsolidationCap`, `consolidationCountKey`, `consolidationWeekKey`,
  `@Published var midWeekConsolidationCount`, its init load (around line 286),
  its reset at line ~509 and the two `removeObject` lines at ~527. Update the
  file header comment (lines ~23 and ~52) so it no longer names them.
- `PhaseTraining/Data/PlanStore+Persistence.swift`: `saveConsolidationCount`
  and the header note that names it and `consolidateWeekDetailed`.
- `PhaseTraining/Data/PlanStore+MissedWorkoutAutopilot.swift`:
  `shouldOfferConsolidation(missedDate:now:)` and `consolidateMissed`.
- `PhaseTraining/Data/MissedWorkoutAutopilot.swift`: the
  "Consolidation eligibility" section with `static shouldOfferConsolidation`.
- `PhaseTraining/Data/WeekConsolidator.swift`: whole file (only caller was
  `consolidateWeekDetailed`). Confirm with grep before deleting.
- `PhaseTraining/Data/WorkoutGenerator.swift`: `generateConsolidated` (only
  caller was `consolidateWeekDetailed`).

Tests:
- Delete `PhaseTrainingTests/ConsolidationOfferTests.swift` and
  `PhaseTrainingTests/WeekConsolidatorTests.swift`.
- `PhaseTrainingTests/PlanStoreMissedWorkoutTests.swift`: delete the
  `test_consolidateWeek_*` and `test_consolidateMissed_*` cases and any helper
  left with no caller.
- `PhaseTrainingTests/MissedWorkoutAutopilotTests.swift`: delete the
  `shouldOfferConsolidation` cases and any helper left with no caller.
- `PhaseTrainingTests/WorkoutGeneratorTests.swift`: delete the empty
  `// MARK: - Consolidated (merged) day generation (D3)` line.

## Keep (do not delete)

- `MissedWorkoutEntry.Resolution.consolidated`: it is persisted. Old history
  rows hold `"consolidated"` and must still decode. Only reword its doc comment
  to say it is no longer written (since 2026-12-12) and is kept for old rows.
- The `--seed-missed-consolidation-demo` launch arg and
  `seedMissedConsolidationDemo()` in `App/PhaseTrainingApp.swift`: still used by
  `ConsolidateFlowTests`, `MoveBannerUITests` and `PlanStoreSeamsTests`. Reword
  its doc comment (lines ~764-768) so it no longer says the banner offers
  "Consolidate" or names `consolidateWeek`.
- `WeekPlan.swift:142` comment: drop "D3 consolidation" from the list of focus
  readers, keep the rest.
- UI tests and `.github/ui-shards.json`: untouched.
- Old UserDefaults keys `pt_consolidation_count` / `pt_consolidation_week` on
  existing installs: left in place, nothing reads them.

## Done

- `grep -rn "consolidateMissed\|consolidateWeek\|shouldOfferConsolidation\|WeekConsolidator\|generateConsolidated\|midWeekConsolidationCount\|ConsolidationDecline" PhaseTraining PhaseTrainingTests` prints nothing.
- Run `xcodegen generate` (you are the only builder; two files are deleted).
- These classes pass on slot A:
  `PlanStoreMissedWorkoutTests`, `MissedWorkoutAutopilotTests`,
  `WorkoutGeneratorTests`, `PlanStoreSeamsTests`, `EraseAllDataTests`,
  `StoreResetTests`.

## Slot

Slot A: iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
Log to a file and grep:
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.

Do not commit. Return one final report: files changed, classes run with
pass/fail counts, any decision this brief left open.
