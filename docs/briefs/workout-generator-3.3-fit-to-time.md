# Brief: workout generator 3.3, fit to time

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.3.
Spec: `PLAN-workout-generator.md` (hard checks 6 and 7).
Skill: `phase-training-duration-budget-drop-logic`.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotSessionFit.swift` (new)
- `PhaseTraining/Data/SessionTemplate.swift` (`Slot.estimatedSeconds(sets:)`)
- `PhaseTrainingTests/SlotSessionFitTests.swift` (new)
- `PhaseTrainingTests/SessionTemplateTests.swift` (its own copy of the drop loop goes)

`xcodegen generate` runs once, for the new files.

## Design

`SlotSessionFit.fit(results, toMinutes:)` takes what `SlotFiller` filled and returns rows
with the sets each keeps.

1. Drop optional slots from the end until the session fits.
2. Trim one set at a time: accessory slots, then main, then the lead. Inside a tier, the
   slot with the most sets goes first, the later one on a tie.

Decisions:

- The cut runs after the fill. Filling a shorter template could hand a dropped slot's
  movement to a later slot, which would add a movement to the shorter session.
- The order of cuts is fixed and minutes decide how far to go, so every shorter session is
  part of the longer one.
- The set floor is 2 for every slot. The templates store no floor, and every slot starts at
  2 to 4 sets. 4.1 uses 2 as its lower set limit.
- Minutes are working minutes against the full session length, with no warm-up taken off,
  as written routines are measured (`AuthoredRoutineSelector.estimatedMinutes`) and as 2.2
  sized the templates.
- At 30 minutes and up only step 1 runs, since required slots take 17 to 30 minutes. With
  every slot at the floor they take 12 to 21, so a 15-minute session can stay over. `fit`
  returns it and 4.1 fails it, which serves the written routine (4.2).

## Done

`SlotSessionFitTests` and `SessionTemplateTests` pass on slot A,
`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
