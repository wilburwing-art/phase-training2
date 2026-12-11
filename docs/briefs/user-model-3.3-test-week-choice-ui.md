# Brief: user model 3.3, test-week opt-in and choice UI

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 3.3. Builds on 3.2
(`docs/briefs/user-model-3.2-test-week-planner.md`, commit b74e856).

## What exists

- `TrainingMemory.testWeeksOptIn: Bool` (default false). Nothing in the UI sets it.
- `ArcDeloadChoice` (`Data/WeekOverrides.swift`): `applied`, `declined`, `testWeek`.
- `PlanStore.generate` (`Data/PlanStore+Generation.swift`) stores `.testWeek` on
  the arc week's first generate when opted in, else `.applied`. A stored choice
  is never re-evaluated.
- `PlanStore.isArcDeloadWeek` and `declineArcDeload(memory:)` in the same file.
  `updateOverrides(memory:_:)` (`PlanStore+Validation.swift:83`) saves and regenerates.
- `ArcDeloadBanner` (`Screens/WeekScreen.swift`, private struct near the bottom)
  shows the text "Three hard weeks in a row, so this week is lighter"
  (`arc-deload-notice`) and a "Train normally" button (`arc-deload-decline`).
- `PhaseTrainingUITests/ArcDeloadNoticeUITests.swift` covers the banner with
  `--ui-test-onboarded --ui-test-reset --seed-plan-demo --seed-arc-deload`.

## Build

1. `PlanStore+Generation.swift`: add `func chooseArcDeload(_ choice: ArcDeloadChoice, memory: TrainingMemory, today: Date = Date())`
   that sets `overrides.arcDeload = choice` through `updateOverrides` (same as
   `declineArcDeload`). Add `var isTestWeek: Bool { overrides.arcDeload == .testWeek && isArcDeloadWeek }`
   only if the banner needs it.
2. `ProfileScreen.swift`, PLAN group, after "Performance goals": a `Toggle`
   "Test weeks", subtitle "Deload weeks test your main lifts", `.tint(Color.accent)`,
   bound to `store.memory.testWeeksOptIn` through `store.update { $0.testWeeksOptIn = $1 }`.
   Follow the look of `CoachSettingsRow` (label `.styled(.body)`, subtitle
   `.font(.monoXS)` in `Color.ink3`) inside a row with the SettingsRow padding,
   surface and stroke. Identifier `profile-test-weeks-toggle`.
   The toggle changes no current week by itself: a stored `applied` stays.
3. `ArcDeloadBanner` gains the current choice and an `onChoose` closure. When
   `memory.testWeeksOptIn || overrides.arcDeload == .testWeek`:
   - choice `.applied`: text unchanged; a second button "Test week"
     (identifier `arc-deload-test-week`, label "Test your main lifts this week")
     beside "Train normally". Tap: `chooseArcDeload(.testWeek, ...)`.
   - choice `.testWeek`: text "Three hard weeks in a row, so this week tests your main lifts";
     the second button reads "Light week" (identifier `arc-deload-light-week`,
     label "Make this a light week instead"). Tap: `chooseArcDeload(.applied, ...)`.
   Not opted in and choice `.applied`: the banner is exactly as today.
   "Train normally" behaves as today in every state.
   Keep both buttons hittable with seven day rows visible (the existing test
   checks this); let the text wrap to 2 lines and the buttons sit in an HStack.
   Buttons use the existing accent style for "Train normally"; the second
   button uses a quiet outline style (`Color.line` stroke, `Color.ink` text).

## Tests (done)

- `TestWeekPlannerTests` (unit, `PhaseTrainingTests`): two new cases.
  (a) a week stored `.applied` for an opted-in lifter, `chooseArcDeload(.testWeek)`
  stores `.testWeek` and the regenerated plan serves a `test-week-` routine on a
  main-lift day (reuse the file's existing fixtures/helpers);
  (b) `chooseArcDeload(.applied)` from `.testWeek` serves none.
  All 19 existing cases still pass.
- `ArcDeloadNoticeUITests` (UI): keep the existing case unchanged. New case
  `test_optIn_offersTestWeekAndSwitches`: same launch args; open Profile tab,
  flip `profile-test-weeks-toggle` on (scroll if needed); Week tab; assert
  `arc-deload-test-week` exists and is hittable beside `arc-deload-decline`;
  tap it; notice label becomes the test-week text and `arc-deload-light-week`
  appears; tap that; notice label returns to the lighter text. Screenshots at
  each state. A third assertion: without the toggle (existing case) no
  `arc-deload-test-week` button exists; add that line to the existing case.
- `ProfileFieldCoverageTests` still passes.

## Slot and project

- Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
  `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
  Run `xcrun simctl bootstatus <UDID> -b` before the first xcodebuild.
- No new Swift files, so no `xcodegen generate` unless the project is missing
  (then this builder runs it).
- Load skill: `phase-training-xcuitest-recipe`.
- Full log to a file, grep with
  `grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.
- Do not commit. Final report: files changed, classes run with pass counts,
  decisions on anything left open.

## Out of scope

Today's eyebrow wording on a test week, results capture (3.4), refinement (3.5),
soreness (3.6).
