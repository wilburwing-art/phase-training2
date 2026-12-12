# Brief: gap 11d 6.2, workout switches as preference

Backlog item: `docs/PLAN-gap-backlog-2026-11d.md` item 6.2. Phase 0 #4 decided
2026-11-18: hand-built routines only (the user's saved `CustomRoutine`s).
Sample (`sample:<season>`) and showcase (`showcase:<id>`) stops never count.

## Why the read has to come from DayOutcome

`overrides.customRoutineByDate` holds the switch, but `WeekOverrides` resets
every Monday (`PlanStore.swift` re-inits it), so a 28-day count cannot read it.
`DayOutcome` (90-day window) already freezes `.switched` sessions, but it does
not record WHICH workout the switch put there: a wheel switch logs
`loggedTemplateId = "gen-<hash>"` (`WeekPlan.swift:296`). So the outcome gains
the id, and PatternEngine counts trained switches. A switch the user scrolled
to and never trained does not count, which is the right noise filter.

## Changes

1. `PhaseTraining/Data/DayOutcome.swift`
   - Add `var switchedRoutineId: String? = nil` (optional, so old payloads
     decode; same shape as `plannedRoutineId`). Doc comment: the saved-workout
     id a `.switched` session ran; nil otherwise and on outcomes recorded
     before 2026-12-12.
   - `derive(...)` gains a parameter `switchedRoutineId: String? = nil` (the
     day's override id). After classification, when `outcome.kind == .switched`
     set `outcome.switchedRoutineId` to that parameter, else to
     `session.templateId` with a leading `"custom-"` stripped (the
     OverrideTodaySheet "start now" path, `CustomRoutine.swift:84`), else nil.
     Do not set it for any other kind, abandoned included.
2. `PhaseTraining/Data/PlanStore+DayOutcomes.swift`: pass
   `switchedRoutineId: overrides.customRoutineId(for: dayStart)`.
3. `PhaseTraining/Data/PatternEngine.swift`
   - `SuggestionRule.switchedRoutine` ("The same saved workout keeps
     replacing the planned session").
   - `SuggestionAction.pinRoutine(id: String, name: String)`: put a saved
     workout first in Today's wheel and the override sheet. Writes no workout.
   - `Inputs.savedRoutines: [String: String]` (id to name). Replace
     `savedRoutineNames` usages by deriving names from it, or keep both; keep
     the diff small and every existing test compiling.
   - `static let switchesNeeded = 3`.
   - `switchedCandidates`: outcomes in window, `kind == .switched`,
     `switchedRoutineId` present in `savedRoutines`, not already pinned
     (see below). Group by id, count distinct sessions, >= 3 qualifies. Id
     `switchedRoutine:<routineId>`. Title "You keep switching to <name>.",
     evidence "Picked over the planned session <n> times in the last 4
     weeks.", accept label "Put it first in my workouts". Sort like the
     other rules (count desc, then id). Append to the candidate list in
     `suggestions` after `routineCandidates`.
   - `static func pinnedRoutineIds(decisions:) -> [String]`: ids from accepted
     `switchedRoutine:` decisions, newest accept first, deduped.
   - `static func rankedSavedRoutines(_ routines: [CustomRoutine], decisions:) -> [CustomRoutine]`:
     pinned ids first in pin order (only those still in `routines`), then the
     rest by `createdAt` descending.
   - `SuggestionDecision.prune`: also keep accepted `switchedRoutine:`
     decisions older than 26 weeks (a pin has no other record). Bounded by
     the number of saved workouts.
4. `PhaseTraining/Data/PlanStore+Suggestions.swift`: fill `savedRoutines`;
   `.pinRoutine` accept writes nothing beyond the decision `record` already
   makes (comment why), returns true.
5. `PhaseTraining/Screens/TodayScreen+Wheel.swift:47`: replace the
   `createdAt` sort with `PatternEngine.rankedSavedRoutines(customStore.routines, decisions: memoryStore.memory.suggestionDecisions)`;
   update the doc comment on `wheelOptions`.
6. `PhaseTraining/Screens/OverrideTodaySheet.swift:86`: iterate the same
   ranked list (memory store is in the sheet's environment; check how it is
   reached and use that).
7. `PhaseTraining/Screens/WeeklyCheckIn/CheckInPatternsScreen.swift:139`:
   icon for `.switchedRoutine`, `"pin"`.
8. Any other exhaustive switch over `SuggestionRule` or `SuggestionAction`
   the compiler flags: handle it. `CoachContext.patternsSection` may share
   the new suggestion with the coach (leave its filter alone).
9. `.claude/skills/phase-training-behavior-signal-inventory/SKILL.md`: the
   workout-switch row now names its reader (PatternEngine
   `switchedRoutine`, via `DayOutcome.switchedRoutineId`).

## Tests (write these; each fails without the change)

`PhaseTrainingTests/PatternEngineTests.swift`, using its existing helpers:
- three `.switched` outcomes in the window with `switchedRoutineId` of a
  saved routine give exactly one `switchedRoutine:<id>` suggestion with
  `.pinRoutine`;
- two give none;
- three switched to `"sample:offSeason"` (not in `savedRoutines`) give none;
- an accepted pin decision: the candidate is not offered again after three
  more switches, and `rankedSavedRoutines` puts that routine first ahead of a
  newer one;
- `prune` keeps an accepted `switchedRoutine:` decision 30 weeks old and
  drops a dismissed one.

`PhaseTrainingTests/DayOutcomeTests.swift`:
- a switched day with `switchedRoutineId: "abc"` records `"abc"`;
- a session with `templateId "custom-xyz"` on a planned lift day records
  `"xyz"`;
- an as-planned session records nil.

## Done

Both classes green on your slot, run as
`-only-testing:PhaseTrainingTests/PatternEngineTests -only-testing:PhaseTrainingTests/DayOutcomeTests`,
full log to a file, grepped with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.
Not a user.db, backup or erase change: `DayOutcome` lives in UserDefaults
(`pt_day_outcomes`), so no required area classes apply.

## Slot and project

- Skills to load: `swift-codable-added-field-breaks-old-payloads`,
  `phase-training-behavior-signal-inventory`.
- Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
  `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
  Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
- No new Swift files, so no `xcodegen generate` unless the project is
  missing; if `PhaseTraining.xcodeproj` does not exist, run it once.
- Do not commit. Final report only: files changed, classes run with counts,
  decisions on anything left open, anything outside scope.
