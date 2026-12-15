# Brief: program quality 3.1, the log pill uses the plan-note math

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 3.1. Spec part 7 in
`PLAN-program-quality.md`. Owner decision 2026-12-13: the plan-note math wins
(e1RM, rep-band remap, autoregulation); the log pill calls it; the personal step
only rounds; hangboard keeps its path.

Agent: builder-heavy. Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. You run `xcodegen generate` (you add new Swift files). Do not commit.

Load first: `.claude/skills/phase-training-prescription-precedence-and-dual-path`,
`.claude/skills/phase-training-freetext-weight-reps-parsing`.

## Today (measured 2026-12-14 on 1342f11a)

- Plan note: `WorkoutGenerator.progressiveOverloadHint`
  (`Data/WorkoutGenerator+Prescription.swift:15-58`). Inputs: `context.priorBest`
  (HistoryProfile estimate), `context.lastAttempt`, `context.attemptHistory`,
  prescribed reps string. Math: `ProgressionDecision.decide` (stepUp 1.025 / hold 1.0
  / stepDown 0.95), `targetLb` (Epley e1RM from prior, mapped to the rep-band
  midpoint, x decision multiplier, 2.5 lb grid, stepUp floored at the mapped base),
  then `AutoregulationEngine` (soften x0.95, amplify +5 lb; skipped when stepDown and
  the adjustment is active). Formatted to 0.5 lb or whole kg. Callers:
  `WorkoutGenerator+Represcribe.swift:58,70`, `AuthoredRoutine.swift:557`.
- Pill: `LogScreen.computeProgressionSuggestion` (`Screens/LogScreenHelpers.swift:39-90`)
  -> `ProgressionSuggestion.suggest(prevSets:targetReps:exerciseName:unit:profile:)`
  (linear +5/+2.5 bump or personal step, RIR hold/jump, plateau add-a-rep, rep-gap
  remap via `fromHistory`, `regulated`), fallback `fromHistory` for a lift never
  logged here. The same two functions feed the Today tile
  (`Screens/TodayScreen+TemplateEditor.swift:95-127`) and the weight-box prefill in
  `SessionStore.buildSession` (`Data/SessionStore.swift:~450-457`).

## Design

1. New `PhaseTraining/Data/LoadRule.swift`, pure, no state:

   ```swift
   enum LoadRule {
       enum Target: Equatable {
           case load(value: Double, decision: ProgressionDecision)  // in `unit`, snapped to the step
           case reps(Int)                                           // bodyweight: beat best by one rep
       }
       static func target(prior: PriorBest?, last: LastAttempt?,
                          adjustment: AutoregulationEngine.Adjustment,
                          targetReps: Int?, exerciseName: String,
                          typicalStepLb: Double?, unit: String) -> Target?
   }
   ```

   - `prior` nil and `last` non-nil: use `PriorBest(weight: last.weight, reps: last.reps, date: last.date)`.
     Both nil: nil.
   - prior weight 0: `.reps(prior.reps + 1)` (nil when reps 0), today's rule.
   - decision = `ProgressionDecision.decide(prior:last:)`.
   - base lb = Epley e1RM mapped to `targetReps` when both reps > 0, else prior weight.
   - raw = base x decision multiplier; stepUp: max(base, raw).
   - autoregulation exactly as `progressiveOverloadHint` applies it today (multiplier
     then flat +5 lb, skipped when stepDown and active).
   - Convert to `unit` (kg when `unit.lowercased() == "kg"`, `ImportUnitCorrection.kgPerLb`),
     then snap to the nearest multiple of the step. The step is
     `ProgressionSuggestion.personalStep(profile-equivalent typicalStepLb, workingWeight:, unit:, compound: isCompound(name:))`.
     Refactor `personalStep` to take `typicalStepLb: Double?` instead of the profile if
     that is cleaner. A stepUp never lands below base snapped down to the step.
   - Ignore `prior.rir` (the plan note ignores it today).

2. `LastAttempt` gets one shared builder from a list of `LoggedSet` + target reps +
   date, used by `GeneratorContext.buildLastAttempt` and by the pill path, so the two
   reduce last session identically (heaviest done `countsForStrength` set with weight
   and reps > 0, best reps at that weight).

3. `GeneratorContext` gains `loadStepLb: [String: Double] = [:]` (ExerciseKey-keyed,
   from `HistoryProfile.ExerciseProfile.typicalStepLb`), built in `from(...)` from the
   same `HistoryProfile.build` that `buildPriorBest` runs (build it once).

4. `progressiveOverloadHint`: keep layer 1 (strategy override) as is. Layer 2 calls
   `LoadRule.target` with `targetReps: repBandMidpoint(prescribedReps)`,
   `unit: memory.usesImperial ? "lb" : "kg"`, the step from `context.loadStepLb`.
   Format `.load` with the one shared formatter (below) as `"target: <w> lb|kg"`,
   `.reps(n)` as `"target: n reps"`.

5. Pill and its siblings take the core's number:
   - `ProgressionSuggestion.suggest(prevSets:targetReps:exerciseName:unit:profile:)`
     keeps its signature (Today tile and prefill keep compiling) and returns the core
     number: prior = `profile?.estimate`, last = the shared LastAttempt builder over
     `prevSets` with the PREVIOUS session's target reps (see open point A),
     adjustment = `profile?.autoregulation ?? .neutral`, step from
     `profile?.typicalStepLb`. When `prevSets` reduce to nothing but `profile.estimate`
     exists, it is the "never logged here" case: last nil, basis `.history`.
   - `Result.delta` = suggested minus last session's working weight (in unit).
     Basis: `.repRemap` when |last reps - targetReps| > `repGapLimit` (label
     "for N reps"), `.history` for the never-logged case, else `.lastSession` with
     `signedLabel(delta)` / "hold".
   - `LogScreenHelpers.computeProgressionSuggestion`: hangboard branch unchanged.
     Labels: `.repRemap` / `.history` -> SUGGESTED accent (a lighter load for more
     reps is not a back-off); `.lastSession` delta > 0 SUGGESTED accent, < 0 BACK OFF
     danger, 0 HOLD ink2. The "never logged here" fallback now goes through the same
     call (drop the separate `fromHistory` branch if `suggest` covers it).
   - Today tile and `SessionStore.buildSession` prefill: switch their never-logged
     `fromHistory` use to the same core number so boxes, tile and pill agree.
     `ExerciseStrengthSection.swift:59` keeps `fromHistory` (it shows a load for N
     reps from the estimate, no progression).

6. Retired from the pill number (owner decision: plan-note math wins): the RIR
   hold/bigger-jump branch, the plateau add-a-rep branch (`Basis.addRep`), the
   linear bump as an increment, `regulated`. Delete each one that has no caller left,
   plus `bumpFor` if `personalStep` no longer needs it, `targetLb`,
   `progressiveTargetLb`, `steppedTargetLb`, and the stale "2.5%" comment block. Keep
   `fromHistory` (ExerciseStrengthSection) and `priorPerformance` only if still
   called. Update the header comment of `ProgressionSuggestion.swift` to describe
   what it does now.

7. Tests:
   - Update `ProgressionSuggestionTests`, `ProgressionSuggestionProfileTests`,
     `ProgressionEffortTests`, `AutoregulationTests`, `ProgressionDecisionTests`,
     `WorkoutGeneratorRepresribeTests`, `WorkoutGeneratorTests` to the new rule.
     Delete tests whose subject was deleted; rewrite expected numbers by hand from
     the formula, never by copying the new output.
   - New `PhaseTrainingTests/LoadRuleAgreementTests.swift`: 20 fixture histories
     (mix: hit, miss by 1, miss by 2+, beat reps, light day below best, rep gap > 2,
     soften pattern, amplify pattern, kg user, compound and isolation, imported-only
     estimate with no native session, personal step 5 lb and 10 lb). For each, build
     `[SavedSession]`, then `GeneratorContext.from(sessions:...)` ->
     `progressiveOverloadHint` and `HistoryProfile.build(...)` + latest session sets
     -> `ProgressionSuggestion.suggest`, and assert the same weight string. Plus unit
     tests of `LoadRule.target` on the table above.

## Open point A (decide, record, keep going)

The pill only sees `ex.prevSets`. The plan note's `LastAttempt.targetReps` is the
previous session's target. Prefer a read-only accessor on `SessionStore` (the
`prevEx` that `buildSession` already finds carries `targetReps`) over adding a field
to the persisted `LoggedExercise`. If you must add a field to a Codable type, load
`swift-codable-added-field-breaks-old-payloads` and decode it with
`decodeIfPresent`.

## Done

Pass on slot A, one class per run, full log to a file, grepped with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`:
`LoadRuleAgreementTests`, `ProgressionSuggestionTests`,
`ProgressionSuggestionProfileTests`, `ProgressionEffortTests`, `AutoregulationTests`,
`ProgressionDecisionTests`, `WorkoutGeneratorRepresribeTests`,
`WorkoutGeneratorTests`, `GeneratorContextTests` if it exists, `SessionStoreTests`
classes that cover `buildSession` prefill (grep for `buildSession`/`startSession`
in `PhaseTrainingTests/`).
`grep -rn "steppedTargetLb\|progressiveTargetLb\|func targetLb" PhaseTraining PhaseTrainingTests`
prints nothing.

## Final report

One message: files changed, each class run with pass/fail counts, the ruling on
open point A and any other choice the brief left open, anything found outside scope
(do not fix it).
