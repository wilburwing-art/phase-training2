# Brief: program quality 1.2, the planner reads the season timeline

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 1.2. Spec:
`PLAN-program-quality.md` parts 1 and 2. Builds on 1.1
(`Data/SportSeason/SeasonTimeline.swift`, `TrainingMemory.seasonMonthsBySport`).

## Build

1. `PhaseTraining/Data/TrainingMemory.swift`, convenience extension (`:368`):
   - New `func season(for sport: Sport?, on date: Date = Date(), calendar: Calendar = .current) -> SeasonPhase`:
     sport with `seasonMonthsBySport[sport]` set returns
     `SeasonTimeline.phase(on:months:peakDate:calendar:)`; otherwise
     `seasonsBySport[sport] ?? defaultSeason` (today's behavior); nil sport
     returns `defaultSeason`.
   - `seasonForPlanner` returns `season(for: primarySport)`.
   - New `func currentPhaseStart(on date: Date = Date(), calendar: Calendar = .current) -> Date?`:
     primary sport with months set: the first day of the run of days ending
     at `date` whose `SeasonTimeline.phase` equals today's (walk back at most
     366 days); otherwise `phaseStartedAt ?? onboardedAt`.
   - `weeksInCurrentPhase` reads `currentPhaseStart()` instead of
     `phaseStartedAt ?? onboardedAt`. Same 1-indexed week math.
   - The stored `phaseStartedAt` stays and keeps being written by the season
     editor for the manual path. Do not delete it.
2. Repoint read-only per-sport season lookups to `season(for:)`:
   - `Data/WorkoutGenerator.swift:243`
   - `Coach/CoachContext+ProfileBlocks.swift:15`
   - `Screens/ProfileScreen+RowSummaries.swift:43`
   - `Screens/TodayScreen+Wheel.swift:63` (reading only; the write at `:101`
     stays)
   - `Components/SeasonPhaseBadge.swift:187`: the guard
     `seasonsBySport[s] != nil` also passes when `seasonMonthsBySport[s]` is
     set.
   Writers (`SeasonsEditorSheet`, onboarding, `PhaseTrainingApp.swift:516`,
   `TodayScreen+Wheel.swift:101`) are unchanged.
3. `Data/WeekPlan.swift` `planInputsHash`: when `seasonMonthsBySport` is
   non-empty, also join `"cs:\(seasonForPlanner.rawValue)"`, so a phase flip
   on a month boundary rebuilds the week. Empty maps leave the hash as it is
   today.
4. Load `phase-training-season-engine-wire-into-app` and
   `phase-training-trainingmemory-field-needs-probe` before editing.

## Tests

New `PhaseTrainingTests/SeasonForPlannerDateTests.swift`
(`SeasonForPlannerDateTests`), UTC Gregorian calendar, explicit dates:
- Skiing primary, months Dec to Mar, `seasonsBySport[ski] = .offSeason`:
  `season(for:on:)` is in-season on Jan 15 and off-season on Apr 1 with no
  write to memory (the months win over the manual entry).
- Same sport without months: returns the manual `.offSeason`.
- No primary sport: returns `defaultSeason`.
- `currentPhaseStart(on: Jan 15)` is Dec 1; `on: Oct 20` is Oct 6
  (pre-season start); no months: returns `phaseStartedAt`.
- Hash: with months set, the hash for a memory evaluated on Nov 30 differs
  from the hash on Dec 1 (inject the date: give `planInputsHash` a
  testable path, or compute the `cs:` term through
  `season(for:on:)` behind an internal helper the test can call; keep the
  public `planInputsHash` signature).
- Without months: `planInputsHash` equals the value before this change for
  a fixture memory (compare against a literal computed before the edit).

## Done

These pass on slot A, log grepped per CLAUDE.md: `SeasonForPlannerDateTests`,
`SeasonPhaseTimelineTests`, `SeasonInvariantTests`, `SeasonTimelineTests`,
`ProfileFieldCoverageTests`.

## Slot

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus <UDID> -b` first. This builder runs
`xcodegen generate` (one new test file).

## Rules

Do not commit. One final report: files changed, classes run with pass
counts, decisions where this brief was silent, anything out of scope. On
ambiguity pick the conservative option and record it. Three identical
failures: stop and report.
