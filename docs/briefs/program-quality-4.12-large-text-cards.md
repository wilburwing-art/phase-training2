# Brief: program quality 4.12, Progress cards at large text sizes

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.12. Built by the lead directly: small
layout branches, no new Swift file. Slot A (`3CF80E1F`, DerivedData-A).

Files: `Screens/Progress/ProgressScreen+Heatmap.swift`, `Screens/Progress/ProgressScreen+StatCards.swift`,
`Components/ExerciseTile.swift`, `PhaseTrainingUITests/ProgressScreenUITests.swift`.

## Design

1. Day digits stop growing at `xxxLarge`, the cap the year card uses for its month initials.
2. At accessibility sizes the LESS/MORE legend goes under the month summary, and the target goes under
   the "8w ago" and "this week" row.
3. `ExerciseTile` with a sparkline puts the chart under the text at accessibility sizes and lets the
   meta line wrap. Only Progress uses the sparkline tile; every other tile keeps its layout.

## Done

- `test_cardsAtAccessibilityTextSizes` attaches a screenshot of each card at the smallest and largest
  accessibility sizes and asserts the stacked exercise row (88 pt before, 125 pt after).
- Default-size screenshots of the four cards are pixel-identical before and after.
- ProgressScreenUITests passes in a UI run (tick then, per the test gate).
