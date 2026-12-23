# Brief: workout generator 4.3, full sweep

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.3.
Spec: `PLAN-workout-generator.md`, Hard checks and Gates. Built by the lead without a builder.

## Files

- `SlotSweepTests` (new)
- `PhaseTraining/Data/SessionValidator.swift`: check 9, and muscle credit worked out once per session
- `PhaseTraining/Data/SlotFiller.swift`: what an accessory slot falls back to
- `PhaseTraining/Data/ExerciseFilters.swift`: `MuscleBucket.bucket(forSlug:)` reads a table
- `SessionValidatorTests`, `SlotFillerTests`: a case for each rule
- `.github/workflows/test.yml`: the sweep's stride on push, the full grid nightly

## Grid

A cell is one athlete over four weeks: three build weeks and the deload, each rotated off the ones
before. Uninjured cells cross days (1 to 6), minutes (30, 45, 60, 75), five kits and three levels,
with every focus for no sport and the seasons and focuses in turn for a sport. Injured cells cross
every injury, kit and level, with days, minutes, focus and season in turn. One sport stands for
each family. Every injury with every day count and length is not covered.

Every generated session is rebuilt from the finished workout and validated again. A written
stand-in is checked for the injury and the equipment.

## Result, 2026-12-23

No hard failure. Written share by kit:

| Sweep | Cells | No generated day | Sessions | Bodyweight | Bands | Dumbbells | Barbell | Gym |
|---|---|---|---|---|---|---|---|---|
| no sport | 1080 | 0 | 15120 | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| no sport injured | 840 | 0 | 12948 | 7.7% | 6.1% | 1.9% | 1.6% | 0.9% |
| climbing | 264 | 96 | 2456 | 8.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| climbing injured | 728 | 112 | 6832 | 14.2% | 5.1% | 1.4% | 1.4% | 1.4% |
| mountaineering | 264 | 96 | 2496 | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| mountaineering injured | 728 | 112 | 6758 | 9.8% | 7.9% | 4.0% | 3.4% | 3.6% |
| skiing | 264 | 96 | 2292 | 40.8% | 0.0% | 0.0% | 0.0% | 0.0% |
| skiing injured | 728 | 112 | 6231 | 48.9% | 7.6% | 3.4% | 2.8% | 2.8% |

The 5% limit is per cell and holds for dumbbells and a bench or more. Bodyweight skiers are the
highest share because the catalog has little pulling without a bar.

## What it found

1. A climber with a strength or size focus gets written sport days that already press more than
   they pull (14 sets to 6 in one week). Check 9 failed the generated legs day for it, and the
   written day served instead pressed again. 244 of 1,496 uninjured days with dumbbells or more.
   Now, where the written days alone press more than they pull, a session fails only if it presses
   more than it pulls itself. Check 8 already treated written days this way.
2. With a lumbar strain no hamstring curl is left, and the accessory slot fell back to a sumo
   deadlift after the day's stiff-leg deadlift. An accessory slot no longer falls back to a lead
   squat or hinge and tries the next kind, here a glute bridge.
3. The validator looked up every movement's muscles again for each muscle checked, about 60% of
   the time in one sample. The uninjured climbing grid went from 109 s to between 12 and 23 s.

## Decisions

- Pec strain and biceps tendinopathy are held out of the 5% limit. The first rules out every
  horizontal press and the second leaves one pull, so some days cannot be filled with any kit.
  The test works this out from the catalog and pins the list to those two. 4.17 covers them.
- `TEST_RUNNER_SLOT_SWEEP_STRIDE=7` runs one cell in 7. The full grid takes about 5 minutes of
  test time locally.
