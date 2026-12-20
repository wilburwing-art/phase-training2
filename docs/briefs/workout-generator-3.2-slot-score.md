# Brief: workout generator 3.2, score and seeded top three

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.2.
Spec: `PLAN-workout-generator.md` (Selection, score).
Skill: `phase-training-generator-bias-weight-pool-not-reorder`.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotScore.swift` (new)
- `PhaseTraining/Data/SlotFiller.swift`
- `PhaseTrainingTests/SlotFillerTests.swift`

`xcodegen generate` runs once, for the new file.

## Design

`SlotScore.pick` ranks what the 3.1 filters left, takes the three best and lets the seed
choose one. Weights live in `SlotScore.Factor.weight`.

| Factor | Weight | Full | Half | None |
|---|---|---|---|---|
| objective, tier half | 15 | the slot's own tier | one tier away | two tiers away |
| objective, load half (strength) | 15 | loaded | | unloaded |
| objective, load half (size) | 15 | bench or machine | free weight | unloaded |
| objective, load half (general) | 15 | loaded | unloaded | |
| experience | 20 | difficulty at the athlete's level or one below | above it, or two or more below | |
| recovery | 20 | prime mover not eased | | eased |
| preference | 20 | | neutral; a quarter per affinity point, a quarter for a goal lift | |
| variety | 10 | not in `recentMovementIDs` | | recent |

Decisions:

- Sunk affinity (-2 or lower) and an unaccepted tier are ranks above the score. A sunk
  movement fills a slot only when it is all that is left; points alone could not promise that,
  since the seed may take the third best.
- Lead and main slots are held for the block, accessory slots rotate by week. The backlog
  names lead slots; the spec says only accessory slots rotate, and the next item's load
  progression needs the same main lift each week.
- A held slot leaves recovery and variety out of its score, because both change inside a
  block. The filter still drops a blocked prime mover, and the held lift returns the week after.
- A block is `PlanArc.buildWeeksBeforeDeload + 1` weeks, as in `SportSeasonGenerator`.
- The stored factor is the one that put the pick furthest ahead of the average candidate.
  Raw points would name the objective nearly every time because it weighs the most.
- The seed hash is djb2 with a SplitMix64 finish. Plain djb2 over `<seed>-<id>` never
  reorders two ids of the same length, whatever the seed (backlog 3.7).

## Done

`SlotFillerTests`: same inputs give the same session, held slots hold for weeks 1 to 3 while
accessories change, a disliked or sunk movement never beats a neutral one, each factor's
points, the stored kind and factor.
Slot A, `-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
