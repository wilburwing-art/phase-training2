# Brief: program quality 4.20, four UI test shards

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.20. Built by the lead directly: a test
class split and a shard list. Slot A (`3CF80E1F`, DerivedData-A). Runs `xcodegen generate` (two new files).

Files: `.github/ui-shards.json`, `.github/workflows/test.yml` (comments),
`PhaseTrainingUITests/ProgressScreenUITests.swift`, new `ProgressLargeTextUITests.swift` and
`ProgressUITestCase.swift`.

## Measured

Test seconds from nightly 49717837057 (d960f974) and UI run 49792571435 (be401fb7, Progress only).

| Suite | Seconds |
|---|---|
| ProgressScreenUITests, 25 cases | 1,503 (large-text 789, the rest 714) |
| Other taps suites | 991 |
| screens suites | 881 |
| flows suites | 1,412 |
| Total | 4,787 |

Setup, build and warm-up took 10 to 13 minutes per job.

## Design

1. `ProgressLargeTextUITests` takes the ten large-text card cases. The header case at the largest size
   (18 s) stays with the other header case.
2. `ProgressUITestCase` holds the helpers both suites call. `scrollTo` and `scrollToTap` stay private to
   `ProgressScreenUITests`, their only caller.
3. Shards: taps 1,261 s (adds BeliefScreenUITests and HistoryMoodUITests), progress 1,272 s, large-text
   984 s, flows 1,270 s. large-text is the light one because 4.19 adds four cases there, about 280 s at
   the average of the current ten (estimate).
4. The `screens` shard is now `progress`. Nothing reads the old name.

## Done

- Cases across the shards add up to the `func test` count.
- A ui=true run is green with every UI shard under 38 minutes (tick then).
