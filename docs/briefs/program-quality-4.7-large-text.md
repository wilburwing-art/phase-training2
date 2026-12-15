# Brief: program quality 4.7, Progress at large text sizes

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.7. Built by the lead directly: three
small layout branches, no new Swift file, no `xcodegen generate`. Slot A (`3CF80E1F`, DerivedData-A).

Files: `Screens/ProgressScreen.swift`, `Screens/Progress/ProgressScreen+StatCards.swift`,
`Components/YearCalendarCard.swift`, `PhaseTrainingUITests/ProgressScreenUITests.swift`.

## Design

1. Header: at accessibility sizes the HISTORY button leaves the overlay and takes its own row under
   the title. `TabHeader` is shared by five tabs and stays as it is.
2. Year rows: at accessibility sizes the swatch, NOW pill and chevron share a top line and the text
   takes the full card width under it. The order of the spoken label does not change.
3. Stat strip: two by two from the smallest size that truncates a label on slot A, found by screenshot.
4. The default size keeps today's layout, branch for branch.

## Done

- New ProgressScreenUITests case at the largest size: PROGRESS and HISTORY frames do not intersect.
  It fails without the change, and it checks that the text size took effect.
- Screenshots at xxxLarge and the largest size: no overlap, no mid-word break, no truncated label.
- ProgressScreenUITests passes in a UI run (tick then, per the test gate).
