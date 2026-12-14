# Brief: program quality 1.1, season months and focus storage

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 1.1. Spec:
`PLAN-program-quality.md` parts 1 to 3.

## Build

1. `PhaseTraining/Data/TrainingMemory.swift`
   - New `struct SeasonMonths: Codable, Hashable { var startMonth: Int; var endMonth: Int }`
     (1 to 12, inclusive both ends; `endMonth < startMonth` wraps the year,
     so Dec to Mar is 12, 3). Put it in the new `SeasonTimeline.swift`.
   - New stored fields:
     `var seasonMonthsBySport: [Sport: SeasonMonths] = [:]`,
     `var focusByPhase: [SeasonPhase: TrainingGoal] = [:]`.
   - CodingKeys, tolerant decode (`(try? c.decode(...)) ?? [:]`, same as
     `seasonsBySport` at `:229`), encode. Do not bump `schemaVersion`.
   - Do not touch `trainingGoal`, `seasonForPlanner` or `phaseStartedAt`.
     Those are items 1.2 and 2.1.
2. New `PhaseTraining/Data/SportSeason/SeasonTimeline.swift`, pure, no
   stores, takes a `Calendar`:
   - `static let preSeasonWeeks = 8`
   - `static func phase(on date: Date, months: SeasonMonths, peakDate: Date?, calendar: Calendar) -> SeasonPhase`
     - in-season: the date's month lies in the range (wrap aware).
     - pre-season: within the `preSeasonWeeks * 7` days before the first day
       of the next season start (the next occurrence of `startMonth` day 1
       after `date`).
     - off-season: otherwise.
     - peak date: when `peakDate` is set and `date` is in
       `[peakDate - preSeasonWeeks weeks, peakDate]`, return `.eventPrep`.
       It wins over the three above. After the peak date it has no effect.
       Taper inside event prep stays with `MesocycleProgression` (unchanged).
   - `struct PhaseBlock: Equatable { let phase: SeasonPhase; let start: Date; let end: Date }`
     (`end` exclusive, start of day).
   - `static func blocks(from start: Date, months: SeasonMonths, peakDate: Date?, count: Int = 12, calendar: Calendar) -> [PhaseBlock]`
     covering `count` calendar months from the start of `start`'s day,
     consecutive equal phases merged, block boundaries at the day a phase
     changes. Compute by walking days with `phase(on:)`; 366 iterations is
     fine.
3. Seams (load `phase-training-trainingmemory-field-needs-probe`):
   - Both fields go into `WeekPlan.planInputsHash` now (`WeekPlan.swift`,
     near `:491`): they drive the plan from 1.2 and 2.1.
   - Coach snapshot: skip for both, with a `skipReason` naming item 2.1
     (the coach already reads the phase).
   - Add both probes to `ProfileFieldCoverageTests`.
4. Backup and erase: `TrainingMemory` already rides the backup envelope and
   the erase. Confirm with the round trip in the tests below; add no new key.

## Tests

New `PhaseTrainingTests/SeasonTimelineTests.swift` (`SeasonTimelineTests`),
UTC Gregorian calendar fixed in the test:
- Dec to Mar: Jan 15 in-season; Mar 31 in-season; Apr 1 off-season;
  Oct 6 pre-season (within 8 weeks of Dec 1); Sep 15 off-season.
- Jun to Aug (no wrap): Jul 1 in-season; Apr 10 pre-season; Oct 1 off-season.
- Single month (5, 5).
- Peak date Mar 1 with Dec to Mar months: Feb 1 is event prep; Mar 2 is
  in-season again.
- `blocks` from Sep 1 for Dec to Mar: off, pre, in, off, with the expected
  boundary dates, total span 12 months, no two adjacent equal phases.
- Decode: a `TrainingMemory` JSON with neither key decodes both to empty; a
  round trip keeps a wrapping `SeasonMonths` and a `focusByPhase` entry.

## Done

These pass on slot A, one class at a time, log grepped per CLAUDE.md:
`SeasonTimelineTests`, `ProfileFieldCoverageTests`, `BackupManagerTests`,
`TrainingGoalTests`, `SeasonPhaseTimelineTests`.

## Slot

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus <UDID> -b` first. This builder runs
`xcodegen generate` (new Swift files).

## Rules

Do not commit. One final report: files changed, classes run with pass
counts, any decision you made where this brief was silent. On ambiguity pick
the conservative option and record it. Three identical failures: stop and
report.
