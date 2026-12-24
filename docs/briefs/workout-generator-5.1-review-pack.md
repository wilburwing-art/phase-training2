# Brief: workout generator 5.1, blind review pack

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 5.1.
Spec: `PLAN-workout-generator.md`, Gates. Built by the lead without a builder.

## Files

- `PhaseTrainingTests/ReviewPackTests.swift`: picks the 20 sessions and writes them as JSON
- `scripts/eval/review_pack.py`: `--build` shuffles them into the pack, `--score` reads it back
- `scripts/eval/test_review_pack.py`
- `scripts/eval/review/pack.md` (the owner fills it in) and `key.json` (the owner does not open it)

## Choices

- **Written half:** every general-fitness routine with a strength or size goal. There are exactly 10,
  8 size and 2 strength, so the strength half of the verdict rests on 2 pairs.
- **Generated half:** for each written session, the same goal and level, the smallest kit that holds
  the written session unchanged, and its length as the session limit. Of every day of every week
  length, the pick has the same body region, then the least used template, then the closest length.
  Nothing about how a session reads takes part in the choice.
- **Length:** one clock for both sources, sets times (3 s a rep, 15 s, the rest), because the app
  estimates the two differently. Nine pairs are within 7 minutes. The lower body pair is 58 against
  40: weekly ceilings hold a generated lower day there. Each page shows its own length.
- **Left off both:** titles, warm-ups, effort, tempo, loads and notes. Generated rows always carry
  effort and the written ones do not, so any of these would name the source.
- **Order:** random seed, kept in `key.json`. The two sessions of a pair are never on neighbouring pages.
- `--build` refuses to replace a pack with answers in it. `--score` lists every blank page.

## Limits

The generator has no push or pull day, so the written push day and pull day are each matched with an
upper body day. A reader who knows that can guess those two.
