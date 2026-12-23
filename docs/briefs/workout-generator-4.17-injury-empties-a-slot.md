# Brief: workout generator 4.17, an injury that empties a required slot

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.17.
Spec: `PLAN-workout-generator.md`, hard checks 1 and 9. Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotFiller.swift`: a required slot an injury emptied is dropped
- `PhaseTraining/Data/SessionValidator.swift`: check 1 allows it, worked out separately
- `PhaseTraining/Data/SlotServing.swift`: the press rule, and the change to a core day
- `PhaseTraining/Data/SportSeason/SessionMix.swift`: `ComplementFocus.withCore`
- `PhaseTraining/Data/SportSeason/AthleteState.swift`: `contraindicatedExerciseIDs` can be changed on a copy
- `SlotSweepTests`: the two injuries are held to the 5% limit like the rest
- `SlotFillerTests`, `SessionValidatorTests`, `SlotServingTests`: a case for each rule

## Tags, checked first

Neither injury has a rehab or prehab row: 103 rows for pec strain and 149 for biceps
tendinopathy, all `contraindicated`. No light press or row was waiting to be restored, so no
tag changed. Some untagged movements look like misses (4.21).

## Design

1. A required slot is dropped when the athlete's injuries, and no other limit, leave it empty:
   it has a movement without them and none with them. At least three movements must stay. This is
   read rested, so soreness on the last movement left still fails the day.
2. A week whose press slots an injury empties is balanced toward the press rule and not failed on
   it, as a climber's in-season week already is. With nothing left to press with, the rule is off,
   so no day changes for it. This covers climbers too, whose pec strain weeks also failed check 9.
3. Upper pull has two movements left with one pull, and Upper push can be cut to two. Such a day
   changes once to Pull + core or Push + core. Without this step 8 cells stayed over 5%.

## Measured 2026-12-23, full injured grid

Cells over 5% written with dumbbells and a bench or more: 59 before (36 pec strain, 23 biceps
tendinopathy), 0 after.

| Written share | Bodyweight | Bands | Dumbbells | Barbell | Gym |
|---|---|---|---|---|---|
| no sport, before | 7.7% | 6.1% | 1.9% | 1.6% | 0.9% |
| no sport, after | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| climbing, before | 14.2% | 5.1% | 1.4% | 1.4% | 1.4% |
| climbing, after | 10.1% | 0.0% | 0.0% | 0.0% | 0.0% |
| mountaineering, before | 9.8% | 7.9% | 4.0% | 3.4% | 3.6% |
| mountaineering, after | 2.2% | 2.5% | 0.0% | 0.0% | 0.0% |
| skiing, before | 48.9% | 7.6% | 3.4% | 2.8% | 2.8% |
| skiing, after | 45.3% | 2.8% | 0.0% | 0.0% | 0.0% |

The uninjured shares are the ones 4.3 recorded. No hard failure in either grid.

## Decisions

- `test_injuriesThatEmptyASlot` is gone with the exemption it pinned. Every injury is now held to
  the 5% limit, so a catalog that loses movements fails the sweep itself.
- The change to a core day is for injuries only. Letting missing equipment trigger it took injured
  bodyweight skiers from 48.9% to 5.3%, which is filed as 4.22 to cover uninjured ones as well.
