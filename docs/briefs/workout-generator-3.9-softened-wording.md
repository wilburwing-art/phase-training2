# Workout generator 3.9: softened loads say what they did

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.9.
Skill: `phase-training-prescription-precedence-and-dual-path`.

## Problem

When the last two sessions averaged under 80% of their asked sets, the load
rule takes 5% off. Two things ignore that:

- `ProgressionSuggestion.suggest` words the result from the decision alone, so
  a lighter number can sit beside "Hit reps last time. Step up." or "Same load,
  add reps."
- `LoadRule.bandReps` asks for one rep more than the weakest set, at a load
  that was cut because sets went unfinished.

## Files

- `PhaseTraining/Data/LoadRule.swift`
- `PhaseTraining/Data/ProgressionSuggestion.swift`
- `PhaseTraining/Data/WorkoutGenerator+Prescription.swift`
- `PhaseTraining/Data/SessionStore.swift`
- `PhaseTraining/Screens/TodayScreen+TemplateEditor.swift`
- `PhaseTrainingTests/ProgressionSuggestionTests.swift`
- `PhaseTrainingTests/LoadRuleAgreementTests.swift`

No new Swift file, so no `xcodegen generate`.

## Design

### Reps

`LoadRule.bandReps` and `ProgressionSuggestion.askedReps` take the adjustment
with no default, so a caller cannot leave it out. On a softened band hold the
ask is the weakest set's reps, clamped to the band. An unfinished set counts as
0 and gives the bottom. Step up, step down and neutral are unchanged: a band
step up ignores soften, so its load is not cut.

The three callers pass the adjustment that prices the same row: the plan note
classifies `attemptHistory`, Today and the session prefill read the profile.

### Words

In `suggest`, a soften with a lighter number (`delta < 0`) and a decision other
than step down reads "Sets were left unfinished in recent sessions. Lighter
load, finish every set." It applies to written rows and band rows. These keep
their wording:

- step down, which soften does not touch
- a softened step up that is not lighter than last time
- the rep remap, which explains the number by today's reps

No number changes except the asked reps of a softened band row.

## Done

`ProgressionSuggestionTests`: softened written step up, softened written hold,
softened band hold, and the cases that keep their wording.
`LoadRuleAgreementTests`: `bandReps` under soften, and a softened band row from
plan note to Log.
Also run `AutoregulationTests`, `ProgressionDecisionTests`,
`ProgressionSuggestionProfileTests`.

Slot A: `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
