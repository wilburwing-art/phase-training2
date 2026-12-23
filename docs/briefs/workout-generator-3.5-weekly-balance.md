# Brief: workout generator 3.5, weekly balance

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 3.5.
Spec: `PLAN-workout-generator.md`, hard checks 8 and 9.
Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotWeek.swift` (new)
- `PhaseTraining/Data/WeeklySetBands.swift` (`liftDays` scales the ceiling)
- `PhaseTraining/Data/SlotSessionDay.swift`, `SlotSessionFit.swift` (a day can start from balanced rows)
- `PhaseTraining/Data/SportSeason/SessionMix.swift` (`easingPressing`, `addingPressing`)
- `PhaseTraining/Data/SetLedger.swift`, `WorkoutGenerator.swift` (counts for loose rows)
- `SlotWeekTests`, `WeeklySetBandsTests`, `SessionTemplateTests`, `GeneratorWeekInvariantTests`

## Design

`SlotWeek.build(days, for:, minutes:, emphasis:, press:)` takes the week in lift index
order, each day generated from a template or written. It is pure, so a rebuilt day gets
the same sets as long as the week's inputs are the same.

1. Fill every generated day as if rested and cut it to the usual minutes.
2. Settle the press rule: 6 push sets for sports that load the legs, half to all of the
   pull sets for climbers. Accessory slots move first, then main, then the lead.
3. If a climber's week still misses the rule, change one day's template and start again:
   `easingPressing` when it presses too much, `addingPressing` when too little.
4. Trim to the ceilings: accessory slots to 2 sets, then drop an optional accessory slot
   for the muscle over, then main slots.
5. Add accessory sets toward the floors while minutes and ceilings allow (4 at most).

`SlotSessionDay.build(balanced:)` then applies soreness, a time chip, the deload and low
energy to one day of that week.

## Decisions

- The ceiling is the experience-scaled whole number times lift days / 3, not rounded
  again. A seventh day counts as six.
- Main slots give sets only as the last step. Without it 75 beginner muscle weeks stayed
  0.5 to 1.5 sets over, because presses alone credit the triceps past 6 sets.
- Where the written days alone pass a ceiling, accessory slots stop at 2 sets and
  nothing is dropped, since no cut can bring the week inside.
- In a deload week the caller passes written sets from before the deload cut.

## Measured 2026-12-23

- No-sport weeks: 1,458 (1 to 6 days, three objectives, levels, gears, weeks and session
  lengths of 30, 60 and 75 minutes). 0 muscle weeks over a scaled ceiling.
- Ski: 396 weeks, 0 under 6 push sets. Climbing: 216 weeks, 0 outside 1:2 to 1:1, 65 of
  them with a changed template.
- Sport weeks do pass ceilings on written sets alone: ski quads 194 weeks and glutes 158,
  climbing back 87. See the note in 4.1.
- A soreness refill puts a muscle back over in 100 of 1,457 cells (3.18).
