# Workout generator 4.5: tests that rebuild a lift day pin the day's clock

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.5. Built by the lead without a builder. Test files only.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## What reads the clock

`generateLift` reads the wall clock through `planClock ?? Date()` in `seasonForPlanner` and `weeksInCurrentPhase`. Both
give a constant unless the memory carries `phaseStartedAt`, `onboardedAt` or season months. `cycleStatus` also reads
`Date()`, only when `peakDate` is set (4.6).

## Changes

| Calls | Change |
|---|---|
| `SorenessSelectionTests.lift` | Fixed `onboardedAt` with no clock: the phase week grew every week. Pinned to the session date. |
| `GeneratorCompositionTests` | Fixture clock fixed at 2026-05-11; `phaseStartedAt` is an offset from it. |
| `SeasonInvariantTests` week sweep | One `now` for the clock, phase start and peak. Wall clock until 4.6 lands. |
| `PlanStoreSeamsTests` sample switch | Pinned to the test's `today`. |
| `FilterCompositionTests`, the two dated grids | Pinned to the session day. |
| The other 15 calls | No date in the memory. One-line comment. |

## Done

The nine classes named in 4.5 pass, and every `generateLift` call in `PhaseTrainingTests/` sets `planClock` or carries
the comment.
