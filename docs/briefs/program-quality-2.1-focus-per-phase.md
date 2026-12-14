# Brief: program quality 2.1, focus per phase replaces the global goal

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 2.1. Built by the lead directly.

## Design

- `TrainingMemory.focus(for: SeasonPhase)` reads `focusByPhase`, falling back to `.sportPerformance`. `currentFocus` is `focus(for: seasonForPlanner)`. `setFocus(_:for:)` writes one phase; `.sportPerformance` clears the entry.
- The stored `trainingGoal` field is gone. Its CodingKey stays as a legacy read: when `focusByPhase` decodes empty and the legacy goal is not sport performance, the goal seeds every phase. The key is no longer encoded.
- `planInputsHash`: the `fp:` term (whole map) is replaced by `tg:<focus of the week's phase>`, present only when that focus is not sport performance. A migrated single goal hashes exactly as before 2.1, and another phase's focus does not rebuild this week.
- Readers: `AthleteState.from` and `ProfileField.assumptionSummary` read `currentFocus`; the coach snapshot prints `goal: <current focus>` plus `focus by phase: ...` when the map is non-empty.
- Writers: `GoalEditorSheet` sets the current phase's focus. Onboarding sets every phase, because the season is picked on the same screen and the current phase can still change after the goal tap.

## Files

`Data/TrainingMemory.swift`, `Data/WeekPlan.swift`, `Data/ProfileField.swift`, `Data/SportSeason/AthleteState.swift`, `Coach/CoachContext.swift`, `Screens/GoalEditorSheet.swift`, `Screens/Onboarding/OnboardingSportSeasonsScreen.swift`, `Screens/Onboarding/OnboardingFlow.swift` (comment); tests `FocusByPhaseTests` (new), `TrainingGoalTests`, `GeneratorCompositionTests`, `ProfileFieldCoverageTests`, `SetupChecklistGoalHistoryTests`.

## Done

FocusByPhaseTests, TrainingGoalTests, GeneratorCompositionTests, ProfileFieldCoverageTests, SetupChecklistGoalHistoryTests, BackupManagerTests, BackupCoordinatorTests, CloudBackupTests pass on slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). The lead runs `xcodegen generate`.
