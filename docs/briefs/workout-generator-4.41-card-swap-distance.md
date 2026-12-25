# 4.41 A card swap leaves a carry's distance on a lift

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.41.

## Defect
`WorkoutDiffBuilder.apply` replaces only hold text on a swap, so Farmer's Carry
at "40-60 ft" swapped for Push-Up leaves Push-Up at "40-60 ft" in the plan.
The live row hides carried text that is not timed, so a live swap at
"8 per side" shows a plain number while a session started later shows the text.

## Design
- A distance is a number followed by a length unit (ft, m, yd, km, mi).
  Minutes and per-side counts are not distances.
- Distance text, new exercise whose catalog dose is not a distance: take its
  catalog dose, else "8-12", and drop the rep band. Same path as hold text.
- Distance text, new exercise dosed by distance: keep it.
- `SessionStore.applyWorkoutDiffToActiveSession` reads the row's label straight
  from the plan slot. The `carriedOver` check goes.

## Files
`WorkoutDiff.swift`, `SessionStore.swift`, and the two test classes. No
`xcodegen`, no migration. Built by the lead, slots A and B.

## Done
WorkoutDiffBuilderTests, SessionStoreActiveSessionApplyTests, PlanStoreSeamsTests.
