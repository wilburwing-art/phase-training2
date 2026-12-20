# Brief: workout generator 3.1, slot filler filters

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.1.
Spec: `PLAN-workout-generator.md` (Selection, hard filters).
Built by the lead without a builder. Skill: none needed (no catalog or serving change).

## Files

- `PhaseTraining/Data/SlotFiller.swift` (new)
- `PhaseTrainingTests/SlotFillerTests.swift` (new)

`xcodegen generate` runs once, for the two new files.

## Design

`SlotFiller.fill(template, for: AthleteState)` walks the slots in order and returns
`.filled` with one result per template slot, or `.failed` with the required slot it could
not fill. Each result lists the kinds tried, and per kind the candidates left and every
dropped movement with its filter. Inputs come from `AthleteState`, so injuries, equipment,
dislikes and recovery mean the same as on the season engine's path.

| Filter | Drops |
|---|---|
| injury | `contraindicatedExerciseIDs` |
| disliked | name contains a `dislikes` fragment |
| experience | `SlotMovement.suits` is false |
| equipment | a required slug is missing; an empty owned set is a full gym |
| recovery | any prime mover in `blockedBuckets` |
| alreadyUsed | an earlier slot took it |

The first failing filter in that order is the one reported.

Decisions:

- Tier ranks and never drops. The spec lists tier under the score. Fill rates, measured
  2026-12-19 on the 32 templates with no repeated movement:

  | Beginner owning | Tier as a filter, template fallbacks only | Tier as a rank, catalog fallbacks added |
  |---|---|---|
  | bodyweight | 1 | 29 |
  | bands | 1 | 32 |
  | dumbbells | 28 | 32 |
  | barbell, dumbbells and bench, full gym | 32 | 32 |

- A slot tries its own kind, the template's fallbacks, then the `slot_fallbacks` defaults.
- A sunk affinity (two or more swaps away) is left to the 3.2 score. Only the avoid-list drops.
- The pick is the first accepted-tier candidate by exercise id. 3.2 replaces it.

## Done

`SlotFillerTests`: one case per filter, injury and equipment together, fallback order,
optional slot dropped, required slot fails.
Slot A, `-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
