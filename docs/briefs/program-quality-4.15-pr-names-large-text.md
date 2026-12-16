# Brief: program quality 4.15, Recent PRs names and the History check row at large text sizes

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.15. Built by the lead directly: two
layout branches, no new Swift file. Slot A (`3CF80E1F`, DerivedData-A).

Files: `Screens/Progress/ProgressScreen+ExerciseCards.swift`, `PhaseTrainingUITests/ProgressScreenUITests.swift`.

## Design

1. A Recent PRs row stacks at accessibility sizes: name, load and gain, then the date. The name wraps.
2. The History check row wraps at accessibility sizes and keeps its chevron beside the text.
3. Below the accessibility sizes both rows keep one line and today's layout.

## Done

- `test_cardsAtTheSmallestAccessibilityTextSize` and `test_cardsAtTheLargestTextSize` also attach Recent
  PRs and the History check row. (One test held both sizes until it ran past the 3 minute CI allowance.) Both read in full with no mid-word break.
- Default-size screenshots of both rows are identical before and after.
- ProgressScreenUITests passes in a UI run (tick then, per the test gate).
