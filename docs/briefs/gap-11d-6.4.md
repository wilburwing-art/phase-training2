# Brief: gap 11d 6.4, unpin a saved workout

Backlog item: `docs/PLAN-gap-backlog-2026-11d.md` 6.4.
Skill to load: none required. Read `PhaseTraining/Data/PatternEngine.swift` (top 120 lines and the "Pinned saved workouts" section) and `PlanStore+Suggestions.swift` first.

## Problem

A pin is an accepted `switchedRoutine:<id>` `SuggestionDecision`. `SuggestionDecision.prune` keeps it forever, `pinnedRoutineIds` reads any accept, and nothing in the UI removes it. Decisions for deleted workouts also stay forever.

## Design

1. `PatternEngine.pinnedRoutineIds(decisions:)`: group `switchedRoutine:` decisions by id, take the newest decision per id (accepted or not). An id is pinned only if that newest decision is accepted. Order stays newest accept first.
2. `SuggestionDecision.prune(_:affinities:savedRoutineIds:now:)`: add `savedRoutineIds: Set<String>? = nil` (nil means unknown: keep the current behavior for existence).
   - Any `switchedRoutine:` decision (accepted or dismissed, inside or outside the window) whose id is not in `savedRoutineIds` is dropped when the set is non-nil.
   - An accepted pin outlives the 26-week window only when it is the newest `switchedRoutine:` decision for its id. An older accept followed by an unpin falls to the normal window rule, so pruning the unpin later cannot bring the pin back.
   - Update the doc comment.
3. `PlanStore.record` passes `savedRoutineIds: customStore.map { Set($0.routines.map(\.id)) }`.
4. `MemoryStore.unpinRoutine(id:now:)` appends `SuggestionDecision(suggestionId: "switchedRoutine:<id>", accepted: false, at: now)` and runs `SuggestionDecision.prune` with `m.exerciseAffinities` (no saved ids: MemoryStore has no routine store). The dismissed decision also starts the normal 56-day cooldown in `PatternEngine.allowed`, so the suggestion can come back only after that and only on new switches. Keep it.
5. UI, `DislikesEditorSheet.swift`: add a `pinnedSection` after `stoppedSection`, same styling. Header "PINNED FROM CHECK-IN". One row per pinned saved workout that still exists (`PatternEngine.rankedSavedRoutines`-style lookup through `@EnvironmentObject CustomRoutineStore`), name plus "Pinned <date>" (the accept date), button "Unpin" with accessibilityLabel "Unpin <name>", calling `store.unpinRoutine(id:)`. Footer: "You chose Put it first in my workouts on these in a weekly check-in. Unpin goes back to newest first." Hidden when empty.
   For the date, add a small `PatternEngine.pinnedRoutines(decisions:) -> [(id: String, pinnedAt: Date)]` or equivalent and build `pinnedRoutineIds` on it, so there is one source of truth.
6. `ProfileScreen+RowSummaries.swift` `dislikesSummary`: count pinned workouts that still exist (`customStore` is an EnvironmentObject on ProfileScreen) alongside dislikes and stopped, so a user with only a pin does not see "None". Single-item text falls back to the workout name.

## Tests (PatternEngineTests)

- Unpin after pin: `pinnedRoutineIds` is empty, `rankedSavedRoutines` goes back to newest first.
- Re-qualify: pin at day 100 ago, unpin at day 60 ago (more than 56 days before now), three switches to the workout in the last 28 days: `run(...)` offers `switchedRoutine:r-pull` again. Same with the unpin 10 days ago gives no suggestion (cooldown).
- Re-pin after unpin (accept newer than the dismissed one) pins again.
- Prune: an old accept followed by an unpin, both past 26 weeks, both dropped; old accept past 26 weeks with an unpin inside the window: accept dropped, unpin kept; `savedRoutineIds: ["other"]` drops an accepted pin for `r-pull` that would otherwise be kept; `savedRoutineIds: nil` keeps it.
- `MemoryStore.unpinRoutine` appends one dismissed decision (use the store pattern already used in the file around line 340).
- Existing tests must keep passing (`test_pinnedRoutineIds_newestAcceptFirst_dedupedAndAcceptedOnly`, `test_prune_keepsOldAcceptedPin_dropsOldDismissedOne`).

## Done

`PatternEngineTests` all green on slot A. Also run `ProfileScreen`-adjacent nothing: no UI test drives the dislikes sheet.

## Slot

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` first.
No new Swift files, so no `xcodegen generate` needed; run it once if the project is missing.
Command: `xcodebuild test -project PhaseTraining.xcodeproj -scheme PhaseTraining -destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2' -derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A -only-testing:PhaseTrainingTests/PatternEngineTests > /tmp/gap-11d-6.4.log 2>&1`, then grep as CLAUDE.md says.

Do not commit. Return one final report: files changed, test counts, any decision you made.
