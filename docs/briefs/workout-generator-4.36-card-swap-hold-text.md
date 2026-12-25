# 4.36 A card swap leaves the old hold text in the plan

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.36.

## Defect
`WorkoutDiffBuilder.apply` copies `existing.reps` on every swap, so a "8s hold"
hang swapped for Push-Up leaves Push-Up at "8s hold" in the plan.

## Design
- A hold is an exercise whose catalog row is `isometric` with a timed dose
  (`CoachDatabase.isHold`). Plank, Reverse Plank and L-Sit were tagged
  `concentric`; the source rows are corrected.
- The old dose is hold text when it is timed and says hold or hang, or its
  exercise is a hold. A circuit's "45 s" of Goblet Squat is work and carries over.
- Hold text, new exercise not a hold: take its catalog dose, else "8-12" (the
  fallback in `PlanStore+Generation`), and drop the rep band.
- An exercise the catalog cannot resolve counts as not a hold.

## Files
`WorkoutDiff.swift`, `CoachDatabase.swift`, `db/source/exercises.json`, both
coach.db copies, and the two test classes. No `xcodegen`.

## Done
WorkoutDiffBuilderTests, SessionStoreActiveSessionApplyTests, PlanStoreSeamsTests,
SlotReasonTests.
