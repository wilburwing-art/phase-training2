# Brief: program quality 3.2, history readers convert kg rows

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 3.2.

Agent: builder. Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. Add no new Swift files, so no `xcodegen generate`. Do not commit.

Load first: `.claude/skills/phase-training-freetext-weight-reps-parsing`.

## Today (measured 2026-12-14 on c62991df)

Rows logged in the app carry unit `lbs` or `bw` (`LoggedExercise.unit(for:)`).
Imported history reaches readers as `kg` rows for a metric lifter
(`ImportedHistorySessions.build`, through `SessionStore.displaySessions` and
`importedSessions`). `kg` is the only unit that needs converting; `lbs`, `+lbs`
and `bw` all mean pounds.

## Design

1. `LoggedExercise.lbPerUnit: Double` in `Data/Session.swift`:
   `LoadRule.isKg(unit) ? 1 / ImportUnitCorrection.kgPerLb : 1`. Use it below and in
   place of the inline `toLb` in `HistoryProfile.build`.
2. Convert to lb (`weight * ex.lbPerUnit`):
   - `SessionStore.bestE1RMByExercise` (`Data/SessionStore+GoalMetrics.swift`)
   - `StrengthStandards.rows`: convert before adding bodyweight; `bestWeightLb` is lb.
     Fix the doc comment that says the data layer does not distinguish units.
   - `MuscleVolume.rows`
   - `TwinInputs.sets(from sessions:)`; fix its comment too.
3. `ProgressAggregates`:
   - `weeklyVolume` sums in the lifter's unit, same rule as
     `ActiveSession.workingVolume(usesImperial:)`. Add `usesImperial: Bool = true` to the
     init and to `ProgressAggregatesCache.aggregates` (and to its `Key`); pass it from
     `ProgressScreen`.
   - `topExerciseSeries`: one series has one unit, the first row's. Convert later rows
     in the other unit into it before comparing or storing.
4. PRs (`SessionStore.personalRecords(in:)`, `allPersonalRecords`, `importedBests`,
   `UserDatabase.bestWeightsByExerciseAndReps`, `qualifyingSetsForPRs`):
   - Every comparison is in lb. `bestWeightsByExerciseAndReps` returns lb, converting in
     the SQL before `MAX` from the `session_exercises` unit column. `PRSetRow` gains
     `lbPerUnit`; `importedBests` returns lb.
   - `PersonalRecord.weight` stays the number as logged in its row
     (`SessionTextExporter.isRecord` matches on it). `previousBest` is converted into
     that row's unit, so `weight - previousBest` is right.
   - A set beats the prior only by more than 0.2 lb. Imported weights are rounded to 0.1
     in the display unit (up to 0.11 lb off), so 135 lb imported as 61.2 kg must not
     make a native 135 lb set a PR.
5. No schema change. `PlateTarget` and `SpokenCue` keep the row's unit: leave them.

## Tests (add to existing classes, each failing without the change)

- SessionStoreGoalMetricsTests: a 100 kg x 5 row gives the e1RM of 220.46 lb x 5.
- StrengthStandardsTests: a 100 kg row and its lb equivalent give the same ratio and
  `bestWeightLb`; a +20 kg pull-up adds 44.1 lb to bodyweight.
- MuscleVolumeTests: kg row volume equals the lb equivalent.
- ProgressAggregatesCharacterizationTests: weekly volume of one kg and one lb session in
  each `usesImperial`; a mixed top-exercise series comes out in one unit; the cache
  recomputes when `usesImperial` flips.
- TrainingLoadModelTests (or wherever `TwinInputs.sets` is tested): kg row in lb.
- SessionStorePRTests: imported or saved 100 kg, then native 205 lbs x same reps is no PR
  and 225 lbs is, with `previousBest` near 220.5; 61.2 kg then 135 lbs is no PR. Cover
  both `personalRecords(in:)` and `allPersonalRecords`.

## Done

These classes pass: the six above plus HistoryProfileTests, GoalTemplateTests,
ImportedHistorySessionsTests, TestResultTests, TwinDiagnosisTests,
SessionTextExporterTests, ProgressStatStripTests, ProgressFormattingTests,
CoachContextTests. Full log to a file, grepped as CLAUDE.md says.

Final report only: files changed, classes run with pass/fail counts, decisions on
anything left open, anything outside scope. Change no existing expected value without
naming it in the report.
