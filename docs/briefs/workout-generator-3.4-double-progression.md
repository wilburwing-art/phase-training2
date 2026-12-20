# Workout generator 3.4: double progression inside the load rule

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.4.
Load the skill `phase-training-prescription-precedence-and-dual-path` first.

## Problem

`LoadRule.target` steps the load up as soon as the best set meets the asked
reps. A generated row asks for a band ("8-12"), and the load should hold until
every working set reaches the top of it. `LastAttempt` keeps the best reps
only, so the rule cannot tell 12, 12, 12 from 12, 9, 8.

## Files

- `PhaseTraining/Data/GeneratorContext.swift` (`LastAttempt` only)
- `PhaseTraining/Data/LoadRule.swift`
- `PhaseTraining/Data/WorkoutGenerator+Prescription.swift`
- `PhaseTraining/Data/ProgressionSuggestion.swift`
- `PhaseTrainingTests/LoadRuleAgreementTests.swift`,
  `PhaseTrainingTests/ProgressionSuggestionTests.swift`

No new file, so no `xcodegen generate`. Do not touch any caller: no row passes
a band until 4.2.

## Design

### LastAttempt

Add `var lowestReps: Int? = nil`, last in the struct so existing memberwise
calls compile. `from(sets:...)` fills it: the minimum reps over every set with
`countsForStrength`, at any weight. A working set that was left undone, or is
done with no readable reps, counts as 0. Warm-ups do not count. `weight` and
`reps` keep their current meaning.

### LoadRule.target

New last parameter `repBand: ClosedRange<Int>? = nil`. With nil, every result
is identical to today.

The band branch runs only when `repBand` and `last` are both present and
`repBand.contains(last.targetReps)`. Otherwise the existing path runs. The
check matters: the same lift can be 5 reps on a strength day and 8 to 12 on a
size day, and holding the 5-rep load for 8 to 12 would be wrong. Put the check
in one helper, `LoadRule.bandApplies(_:last:)`, since `suggest` needs it too.
The branch sits after the bodyweight return.

Band decision:
- `lowestReps >= band.upperBound`: `.stepUp`
- best `reps <= band.lowerBound - 2`: `.stepDown` (same two-rep miss the
  written rule uses)
- otherwise `.hold`

Band load, based on `last.weight` in the caller's unit. No Epley mapping: the
load being held is the one on the bar. `step` is `personalStep` on that weight.
- `.hold`: that weight, rounded to cents and not snapped to the grid, so 187
  stays 187 and a kg round trip prints clean.
- `.stepUp`: `snap(weight * 1.025)`, but at least the next grid step above the
  weight. 30 lb x 1.025 snaps back to 30 on a 2.5 grid and would never move.
- `.stepDown`: `snap(weight * 0.95)`, but at most the next grid step below.
  Nil if that is not above 0.

Autoregulation in the band branch: ignore `.amplify`. It fires when two
sessions met the asked reps, which is every normal week inside a band, and
would add 5 lb during a hold. `.soften` applies to `.hold` only (x0.95,
snapped, at most the next grid step below).

### LoadRule.bandReps

`static func bandReps(last: LastAttempt?, band: ClosedRange<Int>) -> Int`, the
reps to aim for: the bottom of the band after a step up, a step down, or when
the band does not apply; on a hold, `lowestReps + 1` clamped to the band. Share
the decision with `target` through one function.

### Pass-through

`progressiveOverloadHint` and `ProgressionSuggestion.suggest` each take
`repBand: ClosedRange<Int>? = nil` last and hand it to `target`, so the plan
note and the Log pill agree for a band row.

In `suggest`, when the band applies: skip the `repRemap` wording, and use
- step up: "Every set reached 12 last time. Step up and start again at 8."
- hold: "Not every set reached 12 last time. Same load, add reps."
- step down: "Reps fell below 8 last time. Back off."
with the band's own numbers.

## Tests to add

`LoadRuleAgreementTests`, through `target` and through the note/pill pair
(`both` gains a band argument defaulting to nil):
- 10, 10, 9 in 8 to 12 holds the load; 12, 12, 12 steps up
- 12, 12, 11 holds (the best set alone does not step up)
- 12, 12 and one undone set holds
- a 30 lb isolation row at 12, 12, 12 goes to 32.5
- 5, 5, 5 in 8 to 12 steps down; 7, 7, 7 holds
- last session asked 5 reps, band 8 to 12: same answer as with no band
- amplify on a hold changes nothing
- kg hold prints the same number it was given
- `bandReps`: 8 after a step up, 10 after 10, 10, 9
- no band: 12, 12, 11 for 12 still steps up, as today

`ProgressionSuggestionTests`: the three band wordings, and `lowestReps` from
`LastAttempt.from` with a warm-up, an undone set and a lighter back-off set.

## Done

`LoadRuleAgreementTests`, `ProgressionSuggestionTests`,
`ProgressionDecisionTests`, `AutoregulationTests` and `WorkoutGeneratorTests`
pass with no existing assertion edited.

## Slot

Slot B: UDID `0929A7A4-66C6-454B-873E-F8349E2FD397`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-B`.
Run `xcrun simctl bootstatus <UDID> -b` first. All five classes go in one
xcodebuild call with five `-only-testing` flags, full log to a file.
Do not commit.
