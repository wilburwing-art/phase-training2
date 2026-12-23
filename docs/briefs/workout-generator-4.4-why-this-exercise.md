# Workout generator 4.4: why this exercise

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.4. Built by the lead without a builder, slot A
(`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`). `xcodegen generate` runs once, for the new files.

## Design

- `SlotReason` (new, `Data/SlotReason.swift`) holds the filled kind, the top factor, and whether the slot is the lead
  and is held for the block. The text is built when shown, so a wording change reaches saved plans.
- `GeneratedExercise.slotReason` is optional and absent on written rows and older plans.
- The detail sheet takes an optional `reason`. Today, the day preview and Log look it up in the plan day by exercise
  id. A movement the lifter swapped in has no plan row, so it shows no reason and needs no clearing.
- Coach swaps rebuild the row and drop the reason. The coach preview swap edits the row in place, so it clears it.
- Log reads the day the session is logged for. A date outside the plan week shows no reason.
- A held slot refilled because its muscle is blocked is a stand-in for one day, so it is not called held.
- `SlotScore.pick` names a factor other than the objective only when the pick is ahead of the average candidate on it.
  Before, a pick behind on the objective could be stored as "recovery" with nothing sore.

Nothing serves generated rows yet. 4.2 sets `slotReason: SlotReason(row.result)` when it turns a row into a
`GeneratedExercise`.

## Done

New `SlotReasonTests` covers every kind and factor. `SlotFillerTests`, `SlotWeekTests`, `WorkoutDiffBuilderTests` pass.
