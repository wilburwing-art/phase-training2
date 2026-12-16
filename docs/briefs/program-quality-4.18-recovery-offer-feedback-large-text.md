# Brief: program quality 4.18, recovery offer buttons and Recent Feedback at large text sizes

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.18. Built by the lead directly: two
layout branches, no new Swift file. Slot A (`3CF80E1F`, DerivedData-A).

Files: `Screens/RecoveryPrePromptRow.swift`, `Screens/Progress/ProgressScreen+ExerciseCards.swift`,
`App/PhaseTrainingApp.swift` (DEBUG seed), `PhaseTrainingUITests/ProgressScreenUITests.swift`.

## Design

1. The two offer buttons stack at accessibility sizes, "Turn on" first.
2. A Recent Feedback row stacks difficulty, hurt areas, note and date at accessibility sizes. Hurt areas
   and note lose their line limits.
3. `--seed-progress-demo` writes no feedback, so the card reads "None yet". A new `--seed-feedback-demo`
   adds two entries. It is a separate flag because hurt areas change muscle recovery.
4. Below the accessibility sizes both cards keep today's layout.

## Done

- Four new tests, one card and one size each, attach the cards and assert the stacking.
- Default-size frames of both cards are identical before and after.
- ProgressScreenUITests passes in a UI run (tick then, per the test gate).
