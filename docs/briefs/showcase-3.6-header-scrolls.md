# Brief: showcase 3.6, Today's header scrolls with the list at every text size

Backlog item: `docs/PLAN-backlog-2026-12-showcase.md` 3.6. Read it in full, and 3.3, 3.4 and 3.5 above it for history.

## Problem

At default text size Today pins `header` (TabHeader with the 60% WorkoutCardPager, season line, coach note) above the list `ScrollView`. With `--seed-plan-demo --seed-ski-primary --seed-season-countdown` the header ends at y=642 and Start starts at y=665.7, so the list gets about 24 pt and the first exercise row cannot be scrolled above Start.

## Decision (lead, 2026-12-06)

Option A: the header scrolls with the list at every text size. 3.3 already does this at accessibility sizes. The card keeps its height (owner decision: about 60% of the screen). The one-screen Today rule was dropped 2026-09-11, so reaching the exercises with one scroll is acceptable. Option B (cut the card when a season or coach line shows) was rejected: it adds a branch and still fails on shorter screens.

## Files to touch

1. `PhaseTraining/Screens/TodayScreen.swift`: lines about 113 to 123. Remove `if !typeSize.isAccessibilitySize { header }` above the ScrollView and make `header` the unconditional first row inside the ScrollView's VStack. Rewrite the comment to say why the header scrolls at all sizes (3.3 at AX5, 3.6 at default size with a season line). Leave the 3.5 `scrolledSecondaryRows` / bottom-stack AX branching alone.
2. `PhaseTraining/Components/WorkoutCardPager.swift`: `cardHeight(_:)` (about line 150 to 163). The pager now always sits inside Today's vertical ScrollView, so `containerRelativeFrame(.vertical)` would read the scroll viewport (3.3 saw the card cut to about 130 pt). Always size from `UIScreen.main.bounds.height * cardHeightFraction`; drop the `containerRelativeFrame` branch and the `@ViewBuilder` if it becomes a plain modifier. Keep `cardHeightFraction` (0.45 AX, 0.6 default). Update the doc comments. Check first that WorkoutCardPager has no other caller that is not inside a vertical ScrollView (`grep -rn "WorkoutCardPager\|TabHeader(" PhaseTraining/`); if one exists, report it and keep its behavior.
3. `PhaseTrainingUITests/TodayListScrolling.swift`: the file header comment says the header sits outside the ScrollView at default sizes. Update it to the new layout. Change code only if the helper cannot bring a below-the-fold row above Start in `maxDrags` (each drag moves 120 pt; the row may now start below the screen bottom, so check whether 4 drags are enough with the ski seeds and raise `maxDrags` default if not).

No other files. Do not run `xcodegen generate` (no new files).

## Skill

`phase-training-xcuitest-recipe` for the UI test files; `simulator-userdefaults-seed` if seeding needs it.

## Slot

Slot A: iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. If you use XcodeBuildMCP, set its session defaults to that simulator first. Nothing else runs on slot A.

## Done

1. `xcodebuild build` green for scheme PhaseTraining on slot A.
2. `xcodebuild build-for-testing` green (UI test target compiles).
3. `build_run_sim` on slot A at default text size with launch args `--ui-test-onboarded --ui-test-reset --seed-plan-demo --seed-ski-primary --seed-season-countdown`: screenshot before scrolling (card title and season line visible, date row below the status bar), then scroll the list (use `xcrun simctl io` / any swipe tool you have; if none, say so) and screenshot showing at least one exercise row above the Start button.
4. Screenshot at `accessibility-extra-extra-extra-large` (`xcrun simctl ui <UDID> content_size accessibility-extra-extra-extra-large`, reset to `large` afterwards) of a fresh `--ui-test-onboarded --ui-test-reset` user: unchanged from 3.3 (date row and "MAINTENANCE" below the status bar, full card title).
5. Do not run the UI test classes locally: the local UI runner hangs. The lead pushes and runs them in CI (`MotivationBatchUITests`, `TapBudgetTests`).

Do not commit. Final report: files changed, build results, screenshot paths and what each shows, any caller found in step 2's grep, anything outside scope.
