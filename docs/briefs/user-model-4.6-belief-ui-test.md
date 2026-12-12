# Brief: user model 4.6, UI test for the belief page

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 4.6. Seed sessions,
outcomes and one test result; open Progress, the row, the page; check each
section and the paywall branch. Done: new `BeliefScreenUITests` passes.

Load first: `phase-training-xcuitest-recipe` (identifiers, element-dump in
failure messages, disabled-tap trap). Read `PhaseTrainingUITests/ProgressScreenUITests.swift`
for the launch/openProgress/scrollTo helpers and copy their shape.

## Files to touch (only these)

1. `PhaseTraining/App/PhaseTrainingApp.swift`: a new DEBUG seed
   `--seed-belief-demo`, inside the existing `#if DEBUG` seed block, next to
   `--seed-progress-demo`, with the same style of comment. It pairs with
   `--seed-progress-demo` (run after it) and writes:
   - one `DayOutcome` per seeded session from the last five weeks (the six
     newest `seedProgressDemo` sessions; the 100-day one is outside the 90-day
     window), `plannedDayKind: .lift`, `kind` = the "as planned" case of
     `DayOutcomeKind`, `sessionId` = the matching `SavedSession.id`,
     `date` = start of that session's day, `recordedAt` = session end. Encode
     with `PlanStore.encoder()` and write to `PlanStore.dayOutcomesKey`.
     To get matching ids, refactor `seedProgressDemo` minimally so the
     session list is built by a helper both seeds call (no second copy of
     the progression table).
   - one `TestResult` for `.bench` dated 4 days back (the 175 lb session):
     weight and e1RM in the unit `TestResults.record` stores (check
     `TestResults.swift`; e1RM via the same formula it uses), `reps: 5`,
     `sessionId` = that session's id, `predicted` set a few units below the
     e1RM. Write through `UserModelStore(defaults: .standard).testResults`.
   Confirm `MemoryStore.wipeAllUserData()` clears `pt_day_outcomes` and
   `UserModelStore.keys` so `--ui-test-reset` runs before the seed lands
   clean (read, do not change).
2. `PhaseTraining/Screens/Progress/BeliefEntryRow.swift`: a DEBUG-only
   `--ui-test-require-pro` launch arg that passes `requirePro: true` to
   `UserModelEntitlement.destination` / the `isLocked` check. Leave
   `UserModelEntitlement.proRequired` a `static let false` and do not touch
   `UserModelEntitlement.swift` (`UserModelEntitlementTests` pins it equal to
   `SupportEntitlement.proRequired`). Shape:
   ```swift
   private var requirePro: Bool {
       #if DEBUG
       if ProcessInfo.processInfo.arguments.contains("--ui-test-require-pro") { return true }
       #endif
       return UserModelEntitlement.proRequired
   }
   ```
3. New `PhaseTrainingUITests/BeliefScreenUITests.swift`. Header comment in
   the repo style says what it covers. Tests:
   - `test_beliefPage_rendersEachSection`: launch with
     `--ui-test-onboarded --ui-test-reset --seed-progress-demo --seed-belief-demo`,
     open Progress, scroll to `progress-belief-row`, tap, wait for
     `belief-screen`. Assert, scrolling inside the sheet as needed:
     `belief-form-strength`; `belief-recovery`; the adherence headline text
     "6 of 6 planned days kept" (re-derive the number from the seed if the
     model counts differently and say so in the report) and at least one
     `belief-weekday-*`; `belief-lift-bench`; `belief-scorecard-test-bench`
     whose label contains "Tested"; `belief-add-correction`. Section ids may
     surface as `otherElements`, `buttons` or `staticTexts`: query with
     `app.descendants(matching: .any)[id]`. Put the element dump in each
     failure message.
   - `test_beliefPage_emptyState`: launch with reset + onboarded only, open
     the page, assert the FORM empty line ("No logged training yet...") and
     the scorecard empty line ("No test weeks yet...") by
     `staticTexts` predicate `BEGINSWITH`.
   - `test_beliefRow_paywallWhenProRequired`: launch with reset + onboarded +
     `--ui-test-require-pro`; the row's label contains "Pro"; tap; assert a
     paywall element (`paywall-restore`, `paywall-unconfigured` or
     `paywall-terms`, whichever the simulator shows with no StoreKit config:
     wait on any of them) and that `belief-screen` does not exist.

## Not in scope

No change to BeliefScreen layout or copy. If an id is missing or does not
surface, add an `accessibilityIdentifier` only; record it in the report.

## Done

- `BeliefScreenUITests`: 3 of 3 pass.
- `UserModelEntitlementTests` and `BeliefScreenModelTests` still pass.

## Slot

Slot A: iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before
the first xcodebuild. Every xcodebuild passes
`-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2'`.
Run UI tests the CI way: `PHASETRAINING_BETA=1 ... CODE_SIGNING_ALLOWED=NO
-only-testing:PhaseTrainingUITests/BeliefScreenUITests`, full log to
`/tmp/claude-501/belief-ui.log`, grep
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:|Executed" <log>`.

This builder runs `xcodegen generate` once after adding the new test file.
Do not commit.
