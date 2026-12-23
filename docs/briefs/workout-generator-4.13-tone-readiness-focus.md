# Workout generator 4.13: tone, readiness, age and a picked focus

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.13. Built by the lead without a builder.
Built once in slot A (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`), run on slots A and B.

## Problem

`SlotServing` read no `GeneratorStrategy`, no readiness score and no age, so a generated day ignored the week's tone,
the coach's changes, low readiness and the 60+ rules. A focus picked on Week, and the stand-in day of a written-only
sport whose routine is blocked, still came from the demand weights that 6.1 deletes.

## Change

| Input | Where it applies | Limit |
|---|---|---|
| Build tone | `SlotWeek.push`, after the week is balanced, lead slots first | weekly ceilings, minutes, press rule |
| Recovery tone, low readiness | `SlotSessionDay.scale`, after the deload cut | 2 sets, or 1 in a deload or on low energy |
| 60 and over | `SessionTemplate.adjusted(forAge:)`, before the day is fitted | 30 s more rest is counted in the minutes; RPE 8 at most |
| Coach's RPE, tempo, load | the finished row | RPE 7 on a sore row or a low-energy day |
| Picked focus, blocked written-only sport | `Server.picking`, from `ComplementFocus.templateId` | weekly ceilings |

- Sport days beside a generated day are counted before a recovery or readiness cut, so the generated day is not given
  the sets they lost. A pushed sport day is counted pushed.
- The other days of a week with a picked focus are counted as they are served without the pick, since nothing rebuilds
  them. The push to pull check is off for that day: the user asked for it.
- Written days ignore tone and readiness, as they do in the shipped app.

## Tests

`SlotServingTests` has a case for each row of the table. Build tone added 73 sets to the non-beginner weeks tested
(30 generated days, beginners included). 160 of 160 picked days were generated, and no day aged 60 fell back to a written one.
