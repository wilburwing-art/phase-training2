# Brief: workout generator 4.1, session validator

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.1.
Spec: `PLAN-workout-generator.md`, Hard checks. Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SessionValidator.swift` (new, nothing calls it yet)
- `SessionValidatorTests` (new)
- `GeneratorWeekInvariantTests` (the two slot path grids also run the validator)

## Design

`SessionValidator.failures(session, for: athlete, in: week)` returns every failed check with a
detail line. Empty means the session may be shown. `Check.rawValue` is the name to record in 4.2.

It takes plain rows (slot position, exercise id, sets, reps, rest, effort) and looks each movement
up in the catalog again, so it does not trust what the filler says it picked. The time estimate,
the set limits, the recovery test and the press rule are written out a second time for the same
reason. It shares `SetLedger`, `WeeklySetBands` and the catalog lookups.

What 4.2 passes:

- `Session.rows`: the day as shown. `Session.rested`: the day's rows from `SlotWeek`, whenever
  soreness, a time chip, a deload or low energy changed them.
- `Week.otherDays`: a generated day's rested rows, or a written day's sets before a deload cut.
- `Week.press`: the same `PressRule` given to `SlotWeek.build`.

## Decisions

- 1: optional rows are held to the vetted lists too. A fallback kind counts as vetted.
- 2: a lead-tier squat or hinge is heavy in any slot. A main-tier one is heavy in a lead or main
  slot, and light work in an accessory slot.
- 3: no template has a power slot, so there is no power rank yet.
- 6: rest must equal the template's, since it states one number.
- 8: a muscle the session does not train is not its failure. The written day and required refill
  exceptions follow the item. A refill is excused only when the week is inside the ceiling without it.
- 8: with a written day in the week, generated sets that pass a ceiling by themselves also pass
  this check if no accessory row is over 2 sets. The 3.5 grid has 3 such ski weeks (triceps).
- 9: read on the rested week. A sore chest or a deload can cost a day its presses, and
  a written routine could not put them back.

## Measured 2026-12-23

- No-sport weeks at 60 minutes, 1 to 6 days, three gears, levels and objectives; each day rested,
  at 30 minutes, on low energy, in a deload and with each muscle sore: 7,100 sessions, 0 failures.
  1,405 more did not build, because a required slot had nothing left.
- Sport weeks with written days beside the generated ones: 396 ski and 216 climbing, 0 failures.
- Injuries, dislikes and later weeks of a block are left to the 4.3 sweep.
