# Brief: user model 2.23, a pending workout card keeps later edits

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.23. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files.

Files: `PhaseTraining/Data/PlanStore.swift`, `PhaseTraining/Coach/MiniWorkoutDiffCard.swift`, `PhaseTrainingTests/PlanStoreSeamsTests.swift`.

## Cause

The card saves the diff it built when it was drawn. `applyWorkoutDiff` writes that diff's whole `after` workout, so any change made since is lost.

## Design

1. `PlanStore.applyAccepted(_: CoachWorkoutProposal)` builds the diff from the day's current workout, saves it and returns it. Nil when the day has no workout or nothing would change.
2. The card applies through it and gives the returned diff to the live session.
3. A pending card resolves again when the plan changes, as `MiniPlanDiffCard` does.

Done: PlanStoreSeamsTests, PlanStoreWorkoutDiffTests, WorkoutDiffBuilderTests, SessionStoreActiveSessionApplyTests.
