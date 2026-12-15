# Brief: program quality 4.4, Week badge shows phase and focus, opens the year

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.4. Spec: `PLAN-program-quality.md` item 9.

Agent: builder. Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. You add Swift files and own `xcodegen generate`. Do not commit.

Load first: `phase-training-tab-time-horizon-rule`, `phase-training-xcuitest-recipe`.

## Today (measured 2026-12-15 on 462ce1da)

- `Components/SeasonPhaseBadge.swift` has one caller, `Screens/WeekScreen.swift:304`. It reads
  "Pre-season · wk 3" (or DELOAD, deload next, TAPER, PEAK) and opens `SeasonsEditorSheet`.
- `Components/YearCalendarCard.swift` is on Progress only. It owns its nested sheets
  (`SeasonsEditorSheet`, `PhaseSheet`) and needs `MemoryStore` and `PlanStore`.
- Progress shows "Nothing yet." to some new users, so a tab switch could land on a screen
  without the calendar. The badge therefore opens a sheet.

## Design

1. Badge text: `phase.compactLabel`, then " · " and `focus.label` when the focus is not
   `.sportPerformance`. Same casing as those labels ("Off-season · Muscle size"). Phase is
   `seasonForPlanner`, focus is `currentFocus`. Build the string in
   `static func label(phase: SeasonPhase, focus: TrainingGoal) -> String` on the badge.
2. Remove the mesocycle code from the badge: `mesoStatus`, the week number, the warning tint
   and `planStore` if nothing else needs it. One accent style stays. `ArcDeloadBanner` covers a
   deload week on this screen and the calendar marks the coming ones. Do not touch
   `MesocycleProgression`; the season engine reads it.
3. Tap opens new `Screens/YearCalendarSheet.swift`: `NavigationStack`, title "Your year" inline,
   `Color.bg`, a `ScrollView` holding `YearCalendarCard()` with 20 pt side padding, a Done button
   (follow `Screens/PhaseSheet.swift` for toolbar, background and color scheme), detent
   `.large`. Pass both stores into the sheet. The card itself does not change.
4. Accessibility: label "Off-season, Muscle size focus" (phase only for sport focus, using
   `phase.label`), hint "Opens your year". Identifier `season-phase-badge-week` stays. Keep the
   header height: the seven rows below are sized from what is left.
5. Stale text: rewrite the header comment of `SeasonPhaseBadge.swift`, the badge mentions in
   `Data/MesocycleProgression.swift:1-5`, `Data/PlanStore+Generation.swift:38-40`,
   `PhaseTrainingTests/SeasonPhaseTimelineTests.swift:4-6` and the `phaseStartedAt` probe in
   `PhaseTrainingTests/ProfileFieldCoverageTests.swift:92-100` (`weeksInCurrentPhase` is now read
   by the generator, the widget and the day preview, not the badge). Comments and the skip reason
   only. No em or en dashes in text you write.

## Tests

- New `PhaseTrainingTests/SeasonPhaseBadgeTests.swift`: the label omits sport focus, includes
  each other focus, and uses "Maintenance" for maintenance.
- `PhaseTrainingUITests/SeasonMonthsUITests.swift`: the existing test now goes badge, then
  `year-calendar-edit-months`, then the Seasons sheet. Its assertions stay.
- New case in that class, `test_weekBadge_opensYearCalendar`: launch with the same arguments,
  tap `season-phase-badge-week`, assert nav bar "Your year", `year-calendar-card` and
  `year-calendar-block-0`; open the current block, pick `goal-size`, Done, Done; the badge
  label then contains "Muscle size focus". Attach screenshots of the Week header and the sheet.

## Done

- `SeasonPhaseBadgeTests`, `ProfileFieldCoverageTests`, `SeasonPhaseTimelineTests` and
  `SeasonMonthsUITests` pass on slot A (`-only-testing:` per class, full log to a file, grep per
  CLAUDE.md).
- `bash scripts/quality/verify_font_tokens.sh` exits 0.
- `grep -rn "SeasonPhaseBadge(style: .full" PhaseTraining` prints nothing.
- Final report: files changed, pass counts per class, log and xcresult paths, decisions, and
  anything outside scope. No interim messages. Three identical failures: stop and report.

## Ruling at review (2026-12-15)

Seasons is not nested in the year sheet. `YearCalendarCard.onEditMonths` closes the year sheet and
`SeasonPhaseBadge` then presents Seasons, since the month menus did not open from the nested sheet
or from a full-screen cover. This replaces "the card itself does not change" in design item 3.
