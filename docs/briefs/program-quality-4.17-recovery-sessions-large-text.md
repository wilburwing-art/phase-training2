# Brief: program quality 4.17, recovery rows and Recent Sessions at large text sizes

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.17. Built by the lead directly: two
layout branches, no new Swift file. Slot A (`3CF80E1F`, DerivedData-A).

Files: `Screens/ProgressRecoverySection.swift`, `Screens/Progress/ProgressScreen+ExerciseCards.swift`,
`PhaseTrainingUITests/ProgressScreenUITests.swift`.

## Design

1. A recovery row stacks the percentage under the name and subtitle at accessibility sizes. If a long
   word still breaks beside the figure, the figure goes above the text.
2. A Recent Sessions row stacks date, name and duration at accessibility sizes. The name wraps and the
   date loses its fixed 56 pt column.
3. The two stat tiles on the recovery card stack at accessibility sizes ("WORKOUT" broke at the largest).
4. Below the accessibility sizes all three keep today's layout.

## Done

- Four new tests, one card and one size each, attach the cards and assert the stacking. They are separate
  from `checkCards`, and from each other, to stay inside the 3 minute CI allowance.
- Default-size screenshots of the recovery rows and Recent Sessions are identical before and after.
- ProgressScreenUITests passes in a UI run (tick then, per the test gate).
