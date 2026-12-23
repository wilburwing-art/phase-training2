# Workout generator 4.20: a beginner's limits on a generated day

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.20. Built by the lead without a builder.
Built in slot B (`-derivedDataPath ~/Library/Developer/Xcode/DerivedData-B`), run on slots A and B.

## Problem

`SetScheme.adjusted` holds a beginner to RPE 7, 3 sets and a 6 to 8 rep floor. The slot path applied none of these.
Stored templates past those limits: all 7 strength leads (3 to 5 reps, RPE 8), the strength main slots (5 to 8 reps),
the two 4-set slots in the size templates, and every slot at RPE 7.5 to 9.

## Change

- `SessionTemplate.adjusted(experience:age:)` replaces `adjusted(forAge:)`. A beginner's slots take at most 3 sets and
  RPE 7, and a band starting under 6 reps becomes 6 to 8. The 60 and over rules stack on top.
- `SlotServing` calls it before the week is filled and fitted, so the minutes, the weekly balance, the validator and
  the load hint all read the beginner's slot.
- The limits are named constants on `SetScheme`, read by both paths.
- `SlotSweepTests` judges each served day against the same adjusted template.

## Decisions

- An advanced athlete's template is unchanged. Extra sets come from the weekly balance.
- The 3-set cap is on the template. The weekly balance can still raise a row past it, as a build week does.
  In the new test's 72 beginner weeks this happens to 1 of 901 rows.
- RPE 7 still counts as a hard set (`SetLedger.minimumRPE`), so the weekly ledger keeps every beginner row.

## Tests

`SlotServingTests.test_beginner_keepsTheirLimits`: three goals, six week shapes, four session lengths. 901 rows, 74 with
raised reps, 0 days served written. `SlotServingTests.test_adjustedTemplate_byExperienceAndAge` covers every template.

`SlotSweepTests`, full grid: 0 failed checks and 0 cells over 5% written. Skiers with bodyweight only are written as
often as in 4.17 (204 of 500 uninjured days, 648 of 1,432 injured), which 4.22 covers.
