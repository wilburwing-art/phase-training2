# Brief: program quality 4.1, season months picker

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.1.

Agent: builder. Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. You add Swift files and own `xcodegen generate`. Do not commit.

Load first: `.claude/skills/phase-training-xcuitest-recipe`,
`.claude/skills/phase-training-tap-budget-is-a-floor`.

## Today (measured 2026-12-15 on 3efa94a9)

- `TrainingMemory.seasonMonthsBySport: [Sport: SeasonMonths]` exists and every
  planner read goes through `season(for:on:calendar:)`. Nothing in the app writes it.
- Once a sport has months, `season(for:)` ignores its `seasonsBySport` entry.
- `SeasonsEditorSheet` and `OnboardingSportSeasonsScreen` write only the manual entry.
- `SportsEditorSheet` drops `seasonsBySport[sport]` when a sport is deselected.

## Design

1. `Data/TrainingMemory.swift`, in the "Convenience accessors" extension:
   - `mutating func setSeasonMonths(_ months: SeasonMonths?, for sport: Sport, on date: Date = Date(), calendar: Calendar = .current)`.
     Writes or clears the entry. Leaves `seasonsBySport` alone, so clearing brings the
     manual phase back. Stamps `phaseStartedAt = date` only when
     `seasonForPlanner(weekOf: date, calendar:)` differs before and after.
   - `mutating func removeSport(_ sport: Sport)`: the removal branch of
     `SportsEditorSheet` (sports, primarySport, seasonsBySport) moved here with its
     comment, plus `seasonMonthsBySport[sport] = nil`. The sheet calls it. Otherwise
     re-adding a sport revives months the user cannot see.
2. `SeasonMonths` (`Data/SportSeason/SeasonTimeline.swift`): `label(calendar:)`, "Dec to Mar"
   from `calendar.shortStandaloneMonthSymbols`; one month ("Jul") when start equals end.
   Clamp out-of-range months the way the timeline does. Leave
   `CoachContext.monthRange` alone: it is fixed English prompt text.
3. New `Components/SeasonMonthsPicker.swift`, used by both screens:
   - Inputs: `sport: Sport`, `months: SeasonMonths?`, `onChange: (SeasonMonths?) -> Void`.
   - A row: "Season months (optional)" caption, a start menu, "to", an end menu, and a
     Clear button when months are set or a start or end is pending. Each menu is a
     `Menu` holding a `Picker` over 1...12 with full month names.
   - Unset must LOOK unset (see the peak date comment in `SeasonsEditorSheet`): the
     menus read "Start" and "End", and no default is written. Hold a lone start or end
     in `@State` and call `onChange` once both are chosen. While one is missing, show
     "Pick an end month" or "Pick a start month" under the row. Once both are set,
     changing either writes straight away. Wrapping ranges (Dec to Mar) need no
     special handling and no warning.
   - Style the menu labels like an unselected `OnboardingChip`, 44 pt hit height.
   - Identifiers `season-months-start-<slug>`, `-end-<slug>`, `-clear-<slug>`.
     Accessibility labels "<Sport> season start month" and "... end month", with the
     chosen month as the value ("Not set" when unset).
4. New in the same file, `DerivedSeasonRow`: shown INSTEAD of the manual chips for a
   sport with months. The phase name styled as a selected chip but not a button, and
   the line "From your season months, <label>. Changes on its own." Identifier
   `season-derived-<slug>` on one combined element whose label is
   "<phase label>, from your season months, <range label>". The phase is
   `memory.season(for: sport)`, which is what Profile's Seasons row shows.
5. `SeasonsEditorSheet`: per sport, the derived row or the manual chips, then the
   picker. Writes go through `setSeasonMonths`. Give the manual chips
   `season-chip-<slug>-<phase.rawValue>` through `OnboardingChip.a11yId`
   (`default` as the slug for the default row).
   `targetDatePhase`: a stale manual entry must not show the date row, so check the
   `.eventPrep` fallback only against sports with no months. When the PRIMARY sport has
   months, always return `.eventPrep` (the timeline turns the date into event prep,
   and event prep can no longer be picked by hand). `defaultSeason == .eventPrep`
   keeps its effect otherwise.
6. `OnboardingSportSeasonsScreen`: the same swap in `perSportPickers`, writing the
   draft through `setSeasonMonths`. Leaving months alone costs no tap and Continue
   stays enabled. No picker in the default or no-sports section.
7. Fix the file header comments that describe the old behavior.

User-facing copy has no dashes.

## Tests

- New `PhaseTrainingTests/SeasonMonthsEditorTests`, fixed dates and an explicit
  Gregorian calendar: set then read; Dec to Mar wraps (Jan 15 in-season, Jul 1
  off-season); clear restores the manual phase; `phaseStartedAt` is stamped when the
  planner phase changes and untouched when it does not or when a secondary sport is
  edited; `removeSport` drops both entries and repoints the primary; `label` for a
  wrapping range and a single month.
- New `PhaseTrainingUITests/SeasonMonthsUITests`, launched with `--ui-test-reset
  --ui-test-onboarded --seed-ski-primary`: Week tab, `season-phase-badge-week`, tap the
  manual Event prep chip for alpine-skiing, set December and March. The derived row
  shows, the manual chips for that sport are gone, and the phase is the one expected
  for today's date (the seed has no peak date): In-season Dec to Mar, Pre-season from
  Oct 6 to Nov 30, Off-season otherwise. Event prep is never the derived answer there,
  so the assert is a real change on any date CI runs. Then Clear, and the Event prep
  chip is back and selected. Attach a screenshot (`keepAlways`) of the set state.

## Done

On slot A, one class at a time, all pass: `SeasonMonthsEditorTests`,
`SeasonForPlannerDateTests`, `SeasonTimelineTests`, `ProfileFieldCoverageTests`
(`PhaseTrainingTests`), then `SeasonMonthsUITests`, `OnboardingGoalUITests`
(`PhaseTrainingUITests`). `python3 scripts/quality/contrast_check.py` reports no new
failure.
