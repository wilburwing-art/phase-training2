# Brief: program quality 4.3, phase sheet with the focus picker

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.3.

Agent: builder. Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. You add and delete Swift files and own `xcodegen generate`. Do not commit.

Load first: `.claude/skills/phase-training-xcuitest-recipe`,
`.claude/skills/phase-training-tap-budget-is-a-floor`,
`~/.claude/skills/sole-entry-point-removal`.

## Today (measured 2026-12-15 on fe3a1e8b)

- `Components/YearCalendarCard.swift` lists one row per phase block. Rows are static text.
- `Screens/GoalEditorSheet.swift` writes the current phase's focus and offers all four
  focuses. It has one presenter, `ProfileFieldEditorHost` (`Components/PlanAssumptionsRow.swift:116`),
  reached through two doors: the Week chip `assumption-chip-goal` and the Plan setup row
  `setup-checklist-row-goal`. Both doors stay and open the new sheet.
- `AuthoredRoutineSelector.availableFocuses(equipment:experience:)` has no app caller.

## Design

1. New `Data/PhaseSheetModel.swift`, pure, no stores:
   - `init(phase: SeasonPhase, memory: TrainingMemory, dateLine: String?)`
   - `phase`, `dateLine`.
   - `objective: String`: `PhaseRule.resolve(sportSlug: memory.primarySport?.slug ?? "general-fitness",
     variant: memory.skiDiscipline ?? .inbounds, season: phase).objective`.
     With no primary sport the `general` strings name "the sport"; use
     "Build strength", "Hold strength while volume builds" and so on only if you find an
     existing sport-free string. Otherwise keep the rule's string.
   - `focuses: [TrainingGoal]`: `availableFocuses` with
     `DemographicProfile.from(memory).allowedEquipmentSlugs` and `memory.experience`, plus
     the phase's stored focus when it is missing from that list, in `TrainingGoal.allCases`
     order. A stored choice always shows as a row, so the sheet never opens with nothing selected.
   - `hidesSomeFocuses: Bool`.
   - `static func dateLine(for phase: SeasonPhase, in model: YearCalendarModel) -> String?`:
     the current block if its phase matches, else the first block with that phase, else nil.
   - On `TrainingMemory`: `mutating func pickFocus(_ goal: TrainingGoal, for phase: SeasonPhase)`:
     calls `setFocus`, and `markStated(.goal)` only when `phase == seasonForPlanner`. The
     Week chip shows the current phase's focus, so a pick for a later phase leaves the chip.
2. New `Screens/PhaseSheet.swift`, `PhaseSheet(phase:dateLine:)`, reads `MemoryStore`:
   - Navigation title is the phase label, inline, with a Done button.
   - Date line (already carries the week count), then "WHAT IT BUILDS" and the objective,
     then "FOCUS" with `OnboardingPickRow`s. Keep the row ids `goal-<rawValue>`.
     Reuse the visual setup of `GoalEditorSheet` (detents, background, spacing).
   - Build the model once when the sheet opens and hold it in `@State`: the lookup queries
     coach.db, and the list must not lose a row after a pick. Selection reads live memory.
   - Footnote: "Applies each time this phase comes around. Strength work follows the focus."
     When `hidesSomeFocuses`, add: "Other focuses show up when a routine fits your equipment and level."
3. `YearCalendarCard`: each block row becomes a plain button that opens the sheet for that
   block, with its existing accessibility label and `year-calendar-block-<index>` id, the
   hint "Opens the phase and its focus", a chevron, and a full-width hit area of at least 44 pt.
   Tapping a block in the strip opens the same sheet. The strip stays hidden from
   accessibility and its marks (today, deload, months) do not take touches.
   Use one `.sheet(item:)` for the phase sheet next to the existing Seasons sheet; hold the
   phase and date line in the item and not the block index.
4. `ProfileFieldEditorHost` `.goal`: `PhaseSheet` for `store.memory.seasonForPlanner`, date line
   from a `YearCalendarModel` built with `arc: []` and today.
   A focus pick must not change the phase shown while the sheet is open.
5. Delete `Screens/GoalEditorSheet.swift`. Update comments that name it.

Colors, type styles and fonts come from the existing tokens. No raw fixed-size fonts:
`bash scripts/quality/verify_font_tokens.sh` must exit 0.
User-facing copy has no em or en dashes.

## Out of scope

4.4 (Week badge), 4.5 (opener date), 4.7 (large text layout), onboarding's goal section.

## Tests

- New `PhaseTrainingTests/PhaseSheetTests.swift`: objective per phase for a ski athlete and
  a sport on the `general` table; full gym offers all four focuses; limited equipment
  (see `FocusRoutineSelectionTests`, `hangboard`) drops size; a stored size focus stays
  listed under that equipment; the date line for a current block, a later block and an
  absent phase; `pickFocus` on a later phase changes only that phase, leaves
  `statedFields` and `planInputsHash` as they were; `pickFocus` on the current phase marks the goal stated.
- `ProgressScreenUITests`: one new case. Launch with `--seed-progress-demo` and
  `--seed-ski-primary`, set December to March from the card's Seasons button (menus as in
  `SeasonMonthsUITests`), tap the row whose label begins "Off-season", pick `goal-size`,
  tap Done, and assert the row's label contains "Muscle size focus". Attach screenshots
  of the open sheet and the card after the pick.
- `ProfileGoalUITests` and `SetupGoalHistoryUITests` cover the two other doors. Their
  assertions should hold unchanged.

## Done

Pass on slot A, one run at a time, full logs in files:
`PhaseSheetTests`, `YearCalendarModelTests`, `FocusRoutineSelectionTests`, `FocusByPhaseTests`,
`SetupChecklistGoalHistoryTests`, and UI classes `ProgressScreenUITests`, `ProfileGoalUITests`,
`SetupGoalHistoryUITests` (target `PhaseTrainingUITests`).
`grep -rn GoalEditorSheet PhaseTraining PhaseTrainingTests PhaseTrainingUITests` prints nothing.
Report the paths of the exported screenshots.
