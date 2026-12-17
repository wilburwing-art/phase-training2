# Workout generator 1.6: weekly set bands

Item: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.6.

Files: `PhaseTraining/Data/WeeklySetBands.swift`,
`PhaseTrainingTests/WeeklySetBandsTests.swift`.

Rules:
- `WeeklySetBands.band(bucket, emphasis, experience:)` returns the weekly hard
  set range, in `SetLedger` units.
- The table is written for an intermediate. Beginner is 0.75 of both ends,
  advanced 1.25, rounded to whole sets.
- Size uses the owner's ranges, with one change: the glute ceiling is 16 in
  place of 12. On the vetted list a squat gives the glutes 0.90 of a set, a
  hinge 0.95 and a single-leg lift 1.00, so mid-range quads (11) and
  hamstrings (9) already bring 13 to 16.
- Sources for each value are in the header of the Swift file. Core, forearms,
  general and the experience scale have no published source and say so there.
- Forearms have a floor of 0: no slot kind trains them.

Done: WeeklySetBandsTests, including three plain weeks of vetted lifts (size,
strength, general) that land inside every intermediate band.

Slot A, `-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
