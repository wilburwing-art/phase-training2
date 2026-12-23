# Brief: workout generator 3.18, a soreness refill keeps the weekly ceilings

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.18.
Spec: `PLAN-workout-generator.md`, hard check 8. Follows the 3.5 brief.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotSessionDay.swift` (`room`, and the cut on refilled rows)
- `PhaseTraining/Data/SlotWeek.swift` (`room(on:of:balanced:for:emphasis:)`)
- `PhaseTraining/Data/SetLedger.swift` (one rule for what a planned set credits)
- `SlotWeekTests`

## Design

`SlotWeek.room` returns, per muscle, the scaled ceiling minus what the week's other days
hold, written days included. `SlotSessionDay.build(balanced:room:)` takes it. After the
refill and before the deload and low-energy cuts, while a muscle is over its room:

1. A refilled accessory row gives a set, down to 2.
2. An optional refilled row is dropped.
3. A refilled main row gives a set, down to 2.

Where the rows that must stay pass the ceiling by themselves, only step 1 runs. Rows the
soreness did not touch are never changed. Without `room` the day behaves as before.

## Decisions

- Step 3 goes past the item's default. `SlotWeek` already takes sets from main slots
  last, and it brings 9 more cells inside. A refilled lead keeps its sets, as in 3.5.
- The press rule is not checked again after a refill. A sore day could already lose its
  pressing before this change.

## Measured 2026-12-23

`SlotWeekTests.test_soreDay_keepsTheWeekInsideTheCeilings`: full gym, week 1, 3 to 6 days,
three objectives and levels, 60 minutes, one sore muscle on one day that trains it.

- 967 cells. 325 build no session, because a required slot has no movement that spares the
  sore muscle. That was so before this change.
- 100 cells over a ceiling before, 17 after. 16 sets trimmed, 78 optional rows dropped.

Still over, with the required slot that causes each:

| Weeks | Day | Sore | Over | Required slot |
|---|---|---|---|---|
| beginner 3d size, general | 1 | quads | glutes | squat, lead |
| beginner 3d strength, general | 2 | hamstrings | back | hinge, lead |
| beginner 4d size | 2 | hamstrings | back | hinge, main (over even at 2 sets) |
| beginner 4d size; 5d all three; 6d size | 4 | hamstrings | back | hinge, lead |
| intermediate 4d strength, size | 4 | glutes or hamstrings | back | hinge, lead (glutes: also single leg, main) |
| intermediate 4d, 5d, 6d size | 4 | back | triceps (4d and 6d shoulders too) | carry, accessory at 2 sets |

## Tests

SlotWeekTests 13, SlotFillerTests 21, SetLedgerTests 12, WeeklySetBandsTests 8,
SlotSessionFitTests 5, SlotReasonTests 7, SessionTemplateTests 14,
GeneratorWeekInvariantTests 15. All pass.
