# Workout generator 4.12: a deload day adds nothing to last week

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.12. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

Two causes, measured over the 13,784 generated deload days of `SlotSweepTests`:

- 106 days gained a movement and 11 changed one. `SlotWeek` had dropped an optional row for a ceiling, and the deload filled the slot again.
- 1,028 days had last week's movements in another order. Core + arms has two core slots, and last week's movements were kept as a set, so the two could trade places. The three days `SlotServingTests` allowed for were this case.

## Change

- `GeneratorContext.weekBeforeLiftIds` and `AthleteState.weekBeforeMovementIDs` keep the order served. `SlotFiller.weekBeforePicks` uses it for ties.
- `SlotWeek.build` takes a deload day's new optional rows away after the week is balanced. A day whose required rows are not last week's keeps every row, since it repeats another session.

## Options compared

Uninjured sport weeks of the sweep, 1,811 deload days. "Exact" is last week's movements, order and 0.7 set cut.

| Option | Exact | Movement added or changed | Movement lost | More sets | Fewer sets |
|---|---|---|---|---|---|
| Order only | 1,756 | 40 | 0 | 1 | 14 |
| Leave the slot empty before balancing | 1,744 | 0 | 2 | 65 | 0 |
| Remove the row after balancing (built) | 1,783 | 0 | 6 | 1 | 21 |

Last week was balanced with the slot filled, so balancing without it leaves its neighbours sets they had given up.
The 28 days left are item 4.19.

## Tests

`SlotServingTests`, `SlotFillerTests`, `SlotWeekTests`, `SlotSweepTests` (new "deload repeats" check on week 4), plus the
planner classes, because the season engine reads the same field.
