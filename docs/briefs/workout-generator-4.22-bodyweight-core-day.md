# Brief: workout generator 4.22, missing equipment moves a day to its core version

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.22.
Spec: `PLAN-workout-generator.md`, hard check 1. Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SlotServing.swift`: the change to a core day no longer asks for an injury
- `PhaseTraining/Data/SportSeason/SessionMix.swift`: `ComplementFocus.withCore` comment
- `SlotServingTests`: an uninjured bodyweight skier's weeks, every season, 2 to 6 days

## Cause

Upper pull and Pull + arms require a biceps slot, and no biceps movement on the vetted list works
without equipment. The day failed on that slot and was served written.

## Design

Any day of the rested week that fails check 1 (a required slot with nothing to fill it, or under
three movements) changes once to its core version, whatever emptied it. Pull + core requires two
pulls and core work, with no biceps slot. The week is planned rested, so soreness never triggers
the change. A day that still fails is served written, as before. `isInjury` had no other use and
is gone.

A skier's week has no Pull + core day of its own, so the change never doubles a title.

## Measured 2026-12-23, full grid

Bodyweight days served written:

| | Before | After |
|---|---|---|
| skiing, uninjured | 204 of 500 (40.8%) | 0 of 500 (0.0%) |
| skiing, injured | 656 of 1,432 (45.8%) | 68 of 1,432 (4.7%) |
| climbing, uninjured | not re-measured | 0 of 500 (0.0%) |
| climbing, injured | 10.6% (4.21) | 32 of 1,432 (2.2%) |
| mountaineering, uninjured | not re-measured | 0 of 500 (0.0%) |
| mountaineering, injured | 2.2% (4.17) | 32 of 1,432 (2.2%) |
| no sport, both | 0.0% injured (4.17) | 0.0% |

Of the 68 left for injured skiers, 56 fail check 1 on the core version too and 12 fail the push to
pull check. No hard failure and no cell over 5% written in any of the eight sweeps.
