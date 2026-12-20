# Brief: workout generator 3.7, season engine tie-breaks

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.7.
Skill: `phase-training-season-generator-engine-pitfalls`.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SportSeason/SportSeasonGenerator.swift` (four sort sites; its own `djb2` is removed)
- `PhaseTraining/Data/SlotScore.swift` (`mixed` is shared)
- `PhaseTraining/Data/WorkoutGenerator.swift` (deload complement days)
- `PhaseTrainingTests/SeasonInvariantTests.swift` (one new case)
- `PhaseTrainingTests/GeneratorWeekInvariantTests.swift` (the deload repeat case covers three blocks)

No new Swift file.

## Design

Plain djb2 over `<seed>-<demand>-<id>` adds the same offset to every id of one length when
the seed changes, so their order is fixed. Re-measured 2026-12-19 on the 127
`sport_movements` ids over 12 weekly seeds: 0 of 3,113 same-length pairs swap with djb2,
3,112 with the mixed hash.

The four sites (slot fill, shortfall backfill, added press, recovery top-up) call
`SlotScore.mixed`. The seeds do not change, so anchors still hold for a block and a deload
week keeps the week before's seed. Only the order of tied movements moves.

The new case runs `generateSession` for weeks 1 to 12 with no recent picks, and takes pairs
with the same primary demand, fatigue cost and id length where at least one was served. It
asks that at least half of them swap. On the old code it found 14 pairs and 0 swaps, now 29
and 19. The rest are pairs with one half never drawn in 12 weeks.

## What the fixed order was hiding

The first run turned two checks red. Probes over more weeks found neither with djb2.

1. Rotation lost a demand in 7 of 36 ski pre-season weeks (`test_check7`). The time fit drops
   the last row, which could be the week's only knee stability movement. It now drops a
   movement whose demand the week still trains, and falls back to the last row.
2. Deload weeks stopped repeating the week before in up to 3 of 225 cells a block. A movement
   that serves two demands could take the slot another one needed. A deload session now tries
   up to 16 tie orders and serves the one closest to last week, stopping at an exact match.
   Added rows prefer last week's movements.
3. On a push-balanced sport's complement day the deload's rounded sets also change the push
   range. When no build matches last week, the day is tried at each push share last week's
   presses could have held. Without this step a beginner swimmer lost a row in 5 of 8 blocks.
   Each share is built once and only the closest gets the full set of tie orders. A day with
   a blocked muscle skips it, since nothing can match.

Measured after: 0 of 216 rotation weeks and 0 of 1,800 deload weeks (8 blocks).
Deload build time on the simulator, debug build: 0 to 14 ms a lift in the usual case, 225 ms
at worst, when nothing can match last week (1,132 ms before the share step was limited).

Two fixed orderings were tried for step 2 (fewest slots served first, costliest first). Each
fixed some cells and broke others.

## Done

`SeasonInvariantTests`, `SeasonFidelityTest`, `GeneratorWeekInvariantTests` and
`RecoveryWeekProbeTests` pass, plus the other classes that run the engine.
Slot A `-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`, slot B `DerivedData-B`.
