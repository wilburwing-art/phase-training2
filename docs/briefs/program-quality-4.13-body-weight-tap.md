# Brief: program quality 4.13, body weight card UI test

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.13. Built by the lead directly: one UI test
file, no app code. Slot A (`3CF80E1F`, DerivedData-A). Skill: `phase-training-xcuitest-recipe`.

File: `PhaseTrainingUITests/ProgressScreenUITests.swift`.

## Design

1. The Progress stack is a plain VStack, so every card exists before any scroll and `scrollTo` returns
   without swiping. The tap then relies on XCUITest's own scroll, which can leave the card at the tab bar.
2. Add `scrollToTap`: drag without momentum until the element's frame sits between the navigation area
   and the tab bar, is hittable, and reads the same frame twice. `scrollTo` keeps its existence check for
   the render assertions.
3. Use it at every site that taps a card reached by scrolling.

## Done

- `test_bodyWeightCard_opensItsLogSheet` passes 10 of 10 on slot A (`-test-iterations 10`, no retry flag).
- ProgressScreenUITests passes in a UI run with 0 failures (tick then, per the test gate).
