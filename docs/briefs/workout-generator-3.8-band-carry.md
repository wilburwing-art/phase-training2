# Workout generator 3.8: carry the rep band to the plan note and the Log pill

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.8.
Load first: `swift-codable-added-field-breaks-old-payloads` and
`phase-training-prescription-precedence-and-dual-path`.

## Problem

`LoadRule.target`, `progressiveOverloadHint` and `ProgressionSuggestion.suggest`
take `repBand` (3.4), but no caller passes one. A row asking for "8-12" reaches
Log as `targetReps: 8`, so its pill would step up on the best set alone.

## Model

`var repBand: ClosedRange<Int>? = nil` on `GeneratedExercise`,
`ExerciseTemplate` and `LoggedExercise`. The standard library encodes it as
`[8, 12]`. Nil means a written row, and every written row behaves as today.

- `GeneratedExercise` decodes by hand: add the coding key, the last init
  argument, and the tolerant `try?` decode its neighbours use.
- `ExerciseTemplate` has a hand-written init: add a last argument.
- No `user.db` column. The band belongs to the live session, like `repsLabel`.
  The next session reads last session's `targetReps` and sets, which are saved.
  `repeatTemplate` therefore does not pass a band, so a repeat acts the same
  before and after a relaunch.

Nothing sets a band in production until 4.2. Do not derive one from a reps
string such as "8-12": written and custom rows carry those.

## Asked reps

One helper in `ProgressionSuggestion`:

    static func askedReps(targetReps: Int, repBand: ClosedRange<Int>?,
                          prevSets: [LoggedSet], unit: String,
                          previous: PreviousSession?) -> Int

No band returns `targetReps`. With one, reduce `prevSets` through
`LastAttempt.from` (asked reps: `previous?.targetReps ?? band.lowerBound`) and
return `LoadRule.bandReps`.

## Call sites

1. `SessionStore.buildSession`: compute `previous` once. `asked` comes from the
   helper. `suggest` gets `targetReps: asked` and the band. The logged row
   stores `targetReps: asked` and the band. Every `String(ex.targetReps)` in the
   prefill becomes `asked`. A band row with a suggestion fills each working set
   with the suggested weight and `asked` reps, as the `repGap` branch does. The
   hang-load branch still goes first. A band row with no suggestion
   (bodyweight, nothing logged) keeps the existing path.
2. `LogScreenHelpers.computeProgressionSuggestion`: pass `ex.repBand`.
3. `TodayScreen+TemplateEditor.progressionSegment`: pass the band at both calls
   with asked reps, and show asked reps in the "4 × 10" meta, so the tile and
   Log show one number. Seed `ExerciseEditorSheet` (`TodayScreen.swift:216`)
   with the same asked reps.
4. Plan note: add `WorkoutGenerator.overloadHint(for row: GeneratedExercise,
   exercise:context:memory:)`. For a band row it calls `progressiveOverloadHint`
   with the band and `prescribedReps: String(LoadRule.bandReps(last:band:))`.
   The plain midpoint of "8-12" is 10, which would give a different load from
   the pill's 8 when the last session sits outside the band. For a nil band it
   passes `row.reps`, as today. Both hints in `WorkoutGenerator+Represcribe.swift`
   use it. Leave `AuthoredRoutine` alone. 4.2 will call this helper too.

Do not change `LoadRule.target`: `test_band_ignoredWhenLastSessionAskedForRepsOutsideIt`
pins its out-of-band behaviour.

## Copy and edit sites

Pass the band through:
- `GeneratedWorkout.toWorkoutTemplate` (`WeekPlan.swift`)
- the active session to template copy in `TodayScreen+Derived.swift`
- `WorkoutDiff` "swap", which keeps the dose
- new rows in `SessionStore.applyWorkoutDiffToActiveSession`

Clear or keep it on an edit:
- `WorkoutDiff` "adjust": clear when `change.reps` is set.
- `applyWorkoutDiffToActiveSession`, changed row: same name and same non-nil
  band keeps the row's `targetReps`, so a sets-only edit does not reset 10 to 8.
  Otherwise existing behaviour, with `repBand = gex.repBand`.
- `updateExercise` in `TodayScreen+TemplateEditor.swift` and
  `DayWorkoutPreviewSheet.swift`: keep the band and the old `targetReps` when the
  reps the editor opened with come back unchanged, else clear it.
- `CoachRequestScreen.swapPreviewExercise`: clear when `slot.reps` is replaced.
- Template swaps that take the picked exercise's default reps: no band.
- `LogScreen.swapExercise`: no change, the dose stays.

Grep for other `GeneratedExercise(`, `ExerciseTemplate(` and `LoggedExercise(`
copies of an existing row and report any not listed here.

## Tests to add

- `LoadRuleAgreementTests`: a row with band 8 to 12 goes through the note
  helper, then `toWorkoutTemplate`, `createSession(from:)` and the pill's
  `suggest` call on the resulting logged row. The note, pill and every prefilled
  working set show one weight, for: 10, 10, 9 (hold, asks 10); 12, 12, 12 (step
  up, asks 8); 5, 5, 5 (step down, asks 8); last session asked 5 reps (outside
  the band, asks 8). Include one kg case. Assert literal weights and reps.
- `SessionPrefillFromHistoryTests`: a row with no band after 12, 12, 11 keeps
  last session's sets.
- Decode: hand-written JSON literals without `repBand` for all three types
  decode to nil, and a row with a band round-trips. `SessionStoreTests` is a fit.
- The clear and keep rules for `WorkoutDiff` adjust and swap, and for
  `applyWorkoutDiffToActiveSession` on a sets-only edit.

Edit no existing assertion. Add cases to existing classes: no new file, so no
`xcodegen generate`.

## Done

These pass in one xcodebuild call, full log to a file: `LoadRuleAgreementTests`,
`ProgressionSuggestionTests`, `SessionPrefillFromHistoryTests`,
`SessionStoreTests`, `WorkoutGeneratorTests`, `BackupManagerTests`,
`BackupCoordinatorTests`, `CloudBackupTests`, and the existing classes covering
`WorkoutDiff`, `applyWorkoutDiffToActiveSession` and watch sync (find them with
grep). Check the executed count per class is above zero.

## Slot

Slot B: UDID `0929A7A4-66C6-454B-873E-F8349E2FD397`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-B`.
Run `xcrun simctl bootstatus <UDID> -b` first. Do not commit. Comments and
docs: no em dashes, no attribution.
