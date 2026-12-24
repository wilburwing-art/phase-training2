# Brief: workout generator 4.24, overhead press injury rows and a week with one press left

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.24.
Spec: `PLAN-workout-generator.md`, hard checks 8 and 9. Built by the lead without a builder.

## Files

- `db/source/exercise_injury_relevance.json`, `PhaseTraining/Resources/coach.db`: 46 rows
- `PhaseTraining/Data/SlotServing.swift`: which press slots an injury empties
- `PhaseTraining/Data/SlotWeek.swift`: a lead can give sets, last
- `SlotServingTests`: a case for the two injuries that leave one press
- `SlotSweepTests`: `cannotPress` counts a single press left as unable to carry the week

## Rows

Rotator cuff, impingement and SLAP rows (18) copy `dumbbell-overhead-press`. AC joint, dislocation,
frozen shoulder, spondylolysis, thoracic outlet, cervical strain and UCL rows (28) copy
`barbell-overhead-press`. All six presses now carry the 12 rows their sibling has.

## What the rows exposed

With an AC sprain or a dislocation the slot list keeps one press, `dumbbell-floor-press`. The rows
alone put 19 injured cells over the 5% written limit, for two reasons:

1. Check 9, 17 sport cells. The 4.17 rule asked of each press slot by itself whether an injury empties
   it. One press answered for all of them, so the week still owed the full push floor. The slots
   are now read a template at a time with the movements already used taken out.
2. Check 8, 2 no-sport cells. The floor press has the triceps as a primary muscle and fills a press slot on
   all three full body days: 2 + 2 + a lead at 3 is 7 sets against a beginner's ceiling of 6. A
   lead now gives sets after every other slot, down to the 2 that fitting to time already allows,
   and only in a week with no written day.

## Measured 2026-12-23, full grid, injured days served written

| | Before | Rows only | After |
|---|---|---|---|
| cells over 5% | 0 | 19 | 0 |
| mountaineering, bands | 36 of 1,424 | 36 | 4 |
| mountaineering, bodyweight | 32 of 1,432 | 32 | 20 |
| mountaineering, dumbbells / barbell / gym | 0 / 0 / 0 | 12 / 44 / 40 | 0 / 0 / 0 |
| skiing, bands | 40 of 1,424 | 40 | 8 |
| skiing, bodyweight | 68 of 1,432 | 68 | 56 |
| skiing, dumbbells / gym | 0 / 0 | 8 / 8 | 0 / 0 |
| no sport, dumbbells | 0 of 2,692 | 8 | 0 |

Climbing, the other kits and every uninjured share are the same before and after. No hard failure.
