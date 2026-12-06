# Brief: showcase 3.1, WorkoutCardPager replaces the title wheel

Backlog item: `docs/PLAN-backlog-2026-12-showcase.md` item 3.1. Spec: `docs/PLAN-showcase.md` part 6.

Load first: `phase-training-tab-time-horizon-rule`, `phase-training-tap-budget-is-a-floor`, `swiftui-fixed-height-from-row-constant`, `phase-training-xcuitest-recipe` (for the snapshot launch arguments).

## Files to touch (only these)

- NEW `PhaseTraining/Components/WorkoutCardPager.swift`
- DELETE `PhaseTraining/Components/WorkoutTitleWheel.swift`
- `PhaseTraining/Components/TabHeader.swift` (swap the view inside `if let wheel`; update the `WheelConfig` comment)
- `PhaseTraining/Screens/TodayScreen.swift` only if a comment names the title wheel

Do NOT touch `PhaseTrainingUITests/WorkoutWheelUITests.swift`. It holds an uncommitted draft that belongs to item 3.2. Do not stage, revert or edit it.

You run `xcodegen generate` (one file added, one deleted). No other builder runs on this item.

## Slot

Slot A: `-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2'`, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. If you use XcodeBuildMCP, set its session defaults to this simulator and derived data first.

## Design

### Move the model

Move `struct WorkoutWheelOption` and all its statics unchanged into `WorkoutCardPager.swift`. `ShowcaseRoutinesTests` and `PlanStoreSeamsTests` call it; their call sites must compile without edits.

### The view

```swift
struct WorkoutCardPager: View {
    let options: [WorkoutWheelOption]
    let selectedId: String
    let onCommit: (WorkoutWheelOption) -> Void
    let onSeeAll: () -> Void
}
```

Same contract as `WorkoutTitleWheel`: the pager does not own the selection. Keep, as they are in the old view:
- `@State scrolledId` with `.scrollPosition(id:)`, `onAppear` sets it to `selectedId`, `onChange(of: selectedId)` follows outside changes, `onChange(of: scrolledId)` fires `UISelectionFeedbackGenerator` prepare + `selectionChanged()` then `onCommit`.
- `.scrollTargetBehavior(.viewAligned)` on a horizontal `ScrollView` + `LazyHStack` + `.scrollTargetLayout()`, `.scrollDisabled(options.count <= 1)`.
- The pips row with SEE ALL (`today-wheel-see-all`) under the cards, hidden from VoiceOver, shown only when `options.count > 1`.
- The accessibility block on the whole pager: `.accessibilityElement(children: .ignore)`, identifier `today-workout-wheel`, label "Today's workout", value = selected title, the hint, `.accessibilityAdjustableAction` moving `scrolledId`, `.accessibilityAction { onSeeAll() }`. For the value, append the goal and minutes when present: "Upper Body Strength, Strength, 45 minutes".

### Card

- Height: about 60% of the screen. Put `.containerRelativeFrame(.vertical) { h, _ in h * 0.6 }` (or an equivalent outside the horizontal scroll view) on the pager's scroll view, not on the cards, so the container is the screen and not the pager's own scroll view. Cards fill the pager's width minus a 20 pt peek of the next card is optional; full width with 12 pt spacing is acceptable. Pick one and record it.
- Contents, top to bottom: title `.styled(.displayL)` (`lineLimit(2)`, `minimumScaleFactor(0.75)`); a row with the goal chip (`goalLabel`, skip when nil) and minutes ("45 MIN", skip when nil); the exercise names (`exerciseNames`, up to 5, one line each, `.styled(.body)`, `Color.ink2`).
- Style: card background and border from `Theme` tokens the app's other cards use (grep for an existing card surface such as the goal tile or `DetectedActivityBanner` and reuse its fill, stroke and corner radius). Selected card text `Color.ink`, others `Color.ink3`, as the wheel did.
- Dynamic Type: the card height stays fixed at 60%. Text grows with the type size. When the names do not fit, drop names from the bottom: wrap the names in `ViewThatFits(in: .vertical)` over 5, 4, 3, 2, 1, 0 names. Nothing may clip at AX5; title and chip always show.

### TabHeader

`WheelConfig` keeps its name and fields. Swap `WorkoutTitleWheel(...)` for `WorkoutCardPager(...)`. The header stays outside Today's `ScrollView`, so the list below gets what the card leaves; the 2026-09-11 one-screen rule relaxation allows that.

## Done

1. `xcodegen generate`, then `xcodebuild build-for-testing -project PhaseTraining.xcodeproj -scheme PhaseTraining` on slot A, full log to a file; `grep -nE "error:|BUILD FAILED|TEST BUILD FAILED" <log>` prints nothing. `grep -rn WorkoutTitleWheel PhaseTraining PhaseTrainingTests PhaseTrainingUITests Shared` prints nothing (the UI-test draft does not name it; if it does, report it and leave the file alone).
2. Install and launch on slot A with `--ui-test-onboarded --ui-test-reset`. `snapshot_ui` (or a screenshot) on Today shows the planned card; swipe left once and the next card reads "Upper Body Strength" with a goal chip, minutes and exercise names. Save both screenshots under `/tmp/showcase-3.1/`.
3. Repeat step 2 at AX5 (`xcrun simctl ui 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 content_size accessibility-extra-extra-extra-large`), screenshots saved, then set it back to `large`. Nothing clipped; the list below the header still scrolls.

Report: files changed, the commands run with their result, the screenshot paths, and any choice you made that this brief left open. Do not commit.
