# Brief: program quality 4.19, Planned / Done and Weekly Check-ins at large text sizes

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.19. Built by the lead directly: one
layout branch, no new Swift file. Slot A (`3CF80E1F`, DerivedData-A).

Files: `Screens/Progress/ProgressScreen+StatCards.swift`,
`App/PhaseTrainingApp.swift` (DEBUG seed), `PhaseTrainingUITests/ProgressLargeTextUITests.swift`.

## Design

1. At accessibility sizes Planned / Done lists one line per week, oldest first: a horizontal bar with the
   count beside it at full size. "8w ago" sits above the list and "last week" below it.
2. Weekly Check-ins keeps its layout. Before screenshots at both sizes show it in full, with wraps only
   between words. Two tests hold that.
3. A new `--seed-past-weeks-demo` writes eight past week plans and five check-ins. It is a separate flag
   so the other Progress tests keep their page length.
4. Below the accessibility sizes both cards keep today's layout.

## Done

- Four new tests, one card and one size each, attach the cards and assert row heights.
- Default-size frames of both cards are identical before and after.
- ProgressLargeTextUITests passes in a UI run (tick then, per the test gate).
