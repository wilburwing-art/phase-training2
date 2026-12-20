# Brief: workout generator 3.6, same-day changes and deload

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.6.
Spec: `PLAN-workout-generator.md`.
Skills: `phase-training-duration-budget-drop-logic`,
`phase-training-periodization-model-no-auto-deload`.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotSessionDay.swift` (new)
- `PhaseTraining/Data/SlotFiller.swift` (a deload week reuses last week's movements)
- `PhaseTraining/Data/SlotScore.swift` (a deload week scores as the week before)
- `PhaseTraining/Data/SlotSessionFit.swift` (`Row` carries its RPE)
- `PhaseTrainingTests/SlotWeekTests.swift` (new)

`xcodegen generate` runs once, for the new files.

## Design

`SlotSessionDay.build(template, for:, minutes:, lowEnergy:)` runs in this order:

1. Fill as if nothing were sore. Soreness in the score would re-rank slots that do not
   load the sore muscle.
2. Cut to the minutes (3.3).
3. Refill the rows whose prime mover is blocked. The rest keep their movement. An optional
   row with no replacement is dropped, and a required one fails the session.
4. Deload: 70% of the sets (`SportSeasonGenerator.deloadSetsFactor`), floor one, same RPE.
5. Eased muscle: the row stays, RPE capped at 7. Low energy: every row capped at 7, one
   set fewer on all but the first, floor one.

Decisions:

- A mildly sore muscle caps the row and keeps the movement, as written days do. The
  score's recovery factor therefore acts only when a blocked slot is refilled.
- The time cut runs before the set cuts, so a lighter day never gains a slot.
- Deload and low energy can go to one set, as on the engine and written paths. The floor
  of two stays for the time cut alone.
- A deload week takes its movements from `AthleteState.weekBeforeMovementIDs`, so it also
  repeats a movement that soreness had swapped in. That set does not say which slot held
  which movement. `SlotFiller` walks the slots in order, and each held slot's own pick,
  made after the slots before it, says which one it had. Two accessory slots that accept
  the same movements can trade them.
- With no week before on record, the deload uses last week's seed and skips recency.

## Done

`SlotWeekTests`, `SlotFillerTests`, `SlotSessionFitTests`, `SessionTemplateTests` and
`RecoveryWeekProbeTests` pass on slot A,
`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
