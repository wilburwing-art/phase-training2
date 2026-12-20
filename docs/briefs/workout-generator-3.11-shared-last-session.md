# Workout generator 3.11: one last-session lookup for the Today tile and Log

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.11.
Load first: `phase-training-prescription-precedence-and-dual-path`.

## Problem

`SessionStore.buildSession` reads last session's row by template id and row id,
then falls back to `userDB.mostRecentExerciseByName`. The Today tile
(`TodayScreen+TemplateEditor`: `todayExerciseTile`, `askedReps(for:)`,
`progressionSegment`) does the first step only. When a workout's exercise list
changes, its template id changes, so the tile takes the never-logged path and
can show another load, or other asked reps on a band row, than Log.
The tile also reads the whole previous session from SQLite several times per row.

## Lookup

In `SessionStore`:

    struct LastLogged {
        let exercise: LoggedExercise
        let previous: ProgressionSuggestion.PreviousSession?
    }
    func lastLogged(for ex: ExerciseTemplate, templateId: String) -> LastLogged?

- Same order as `buildSession` today: template match by `ex.id`, then
  `mostRecentExerciseByName(ex.name)`. `previous` comes from
  `previousSession(forExerciseNamed:prevSets:)` as today, because the Log pill
  resolves it the same way.
- Cached in a private dictionary keyed by template id, row id and name. Cache
  the misses too. Also cache the template's previous session, so one render of N
  rows reads it once. Not `@Published`.
- Cleared in the `savedSessions` `didSet`, beside `historyProfileCache`. Every
  session write must reach the database before `savedSessions` is assigned.
  Check each write path in `SessionStore` (save, commit, delete, saveAll,
  reload, reset after an erase) and report any that does not. The imports
  observer needs no clear: the lookup reads native sessions only.
- `buildSession` uses it in place of its own lookup. No behaviour change there.

## Tile

- `askedReps(for:)` on TodayScreen reads `store.lastLogged`. The editor sheet
  (`TodayScreen.swift:213`) already goes through it.
- Make the load text an internal static function on TodayScreen that takes the
  row, the template id and the store, so a test can call the code the tile runs.
  It makes the Log pill's call: `prevSets: last?.exercise.sets ?? []`,
  `targetReps: asked`, `previous: last?.previous`, the profile and the band.
- Wording stays: `.history` and `.repRemap` show "185 lbs"; `.lastSession` shows
  "185 lbs · +5" or "· hold". A bodyweight row with basis `.history` shows no
  load, as the pill does.
- When `suggest` returns nil, show the first set with `countsForStrength` that
  has a non-empty weight, else nothing. That is what Log prefills. Today's code
  reads `sets.first`, which can be a warm-up row.
- `TodayScreen.previous` stays for the hero's "days ago" and detail lines.

Leave `DayWorkoutPreviewSheet` alone (3.12), and `updateExercise` (3.13).

## Tests

In existing classes, so no `xcodegen generate`. In `LoadRuleAgreementTests`:

1. Lift logged under template "old" with another row id, today's template has a
   different id. Tile load and reps, prefill and pill agree, with literal
   numbers. One plain row and one band row last done at 10, 10, 9 (asks 10).
   Give the profile a stronger older session, so the never-logged path would
   give a different load. Assert that it does, or the test proves nothing.
2. Lift logged under both the same template (older) and another template
   (newer): the tile and Log both use the template match.
3. Cache: look up, save a newer session, look up again, get the new row. Same
   after a delete. A miss then a first save finds the row.
4. A previous session whose first row is a warm-up, where `suggest` returns nil,
   shows the working weight. Skip with a note if that state cannot be reached.

Prove test 1 fails without the fix: disable the by-name step for the tile,
run it, record the failure line, then restore the code.
Edit no existing assertion.

## Done

These pass in one xcodebuild call with the full log sent to a file:
`LoadRuleAgreementTests`, `ProgressionSuggestionTests`,
`SessionPrefillFromHistoryTests`, `SessionStoreTests`, `StoreResetTests`,
`EraseAllDataTests`. Report the executed count per class, each above zero.
If Swift files outside `SessionStore.swift`, the two TodayScreen files and
`LoadRuleAgreementTests.swift` need a change, say why.

## Slot

Slot B: UDID `0929A7A4-66C6-454B-873E-F8349E2FD397`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-B`.
Run `xcrun simctl bootstatus <UDID> -b` first. One test run at a time on the
slot. Do not commit. Comments: short, no em dashes, no attribution.
