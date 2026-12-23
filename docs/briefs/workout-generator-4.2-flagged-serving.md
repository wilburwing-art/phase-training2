# Brief: workout generator 4.2, flagged serving with a written fallback

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.2.
Spec: `PLAN-workout-generator.md`, Pipeline. Built by the lead without a builder.
Skill: `phase-training-authored-routine-serving`.

## Files

- `PhaseTraining/Data/SlotServing.swift` (new): the flag, the rested week, the day, the fallback
- `WorkoutGenerator.swift`: the hook in `buildLift`, `noSessionFits`, one low-energy cut
- `SlotWeek.swift`: `servedBefore`, what each day served last week
- `AthleteState.swift`, `SportSeasonGenerator.swift`: `keepsFullSets`
- `WeekPlan.swift`: `fallbackChecks`, and `isComplementSession` counts a written stand-in
- `SlotServingTests` (new)

## Design

`slot_generator_enabled` is read in debug builds only. A release build returns false, and tests
use `SlotServing.override`. The hook sits after the picked-focus branch and returns nil for a sport day.

1. Plan every day of the week: sport, template or written circuit (endurance focus).
2. Balance the week rested (`SlotWeek.build`). A day that cannot be filled, or fails
   `SessionValidator`, is served written and the week is balanced again around it, one failed
   check at a time.
3. Change the day asked for (`SlotSessionDay.build` with `balanced` and `room`) and validate it.
4. A failure serves a `general-fitness` routine. `GeneratedWorkout.fallbackChecks` holds the
   `Check.rawValue` of each failed check for the 4.3 sweep.

Steps 1 and 2 use no date, so each day of a week sees the same neighbours.

## Decisions

- Fallback order: the goal's routines, then ones the week does not serve yet, then the closest
  mix of muscles, then the closest length. Phase labels are not used.
- The fallback reads recovery as a written day does, because `PlanStore.applyRecovery` compares
  a day with an `authoredRoutineId` that way.
- A climber's in-season and maintenance weeks are balanced toward the press rule and not failed on
  it. With the check on, 60 more days in the test grid were served written.
- An endurance focus serves a written circuit on complement days too, as the spec's template
  section reads.
- A timed or measured movement (Front Plank, Farmer's Carry) shows its catalog time or distance
  and takes no rep band.
- When soreness leaves nothing to serve, the empty day says so and does not blame equipment.

## Measured 2026-12-23

`test_weeksAcrossTheGrid_areBuiltOrWritten`, 45 minutes, 3 and 5 days, every season and level:
1,049 generated days, 67 written, none empty.

| Sport | Kit | Written | Check |
|---|---|---|---|
| Alpine skiing | bodyweight | 25 | requiredSlots |
| Running | bodyweight | 25 | requiredSlots |
| Mountaineering, pre-season | gym 7, home 6 | 13 | pushPull (4.11) |
| Climbing | bodyweight | 4 | requiredSlots |

Each of these was broken on purpose and a test failed: `room`, `servedBefore`, `keepsFullSets`
beside engine sport days, the in-season press exemption, the single low-energy cut.

## Not checked

- The "Why this exercise" line on the simulator (4.10).
- `applyRecovery` rebuilds a day with the week's other picks as recent, which can rotate the
  neighbours it is balanced against. The engine path has the same input.
