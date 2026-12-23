# Brief: workout generator 4.11, the push floor in a mountaineer's week

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.11.
Spec: `PLAN-workout-generator.md`, hard check 9. Built by the lead without a builder.

## Files

- `PhaseTraining/Data/SportSeason/SessionMix.swift`: `addingPressing` for `backCore`
- `PhaseTraining/Data/SlotWeek.swift`: a day can change for the push floor
- `PhaseTraining/Data/SlotServing.swift`: the in-season exemption is for climbers only
- `SlotServingTests`: two cases

## Cause

Upper back + core is the only complement day in the pack rotation that presses. It has one press
slot, which balancing takes to 5 sets at most, and the floor is 6. The pre-season written days do
not make up the difference at any session length. At 30 minutes the press slot is optional and is
cut, which fails in-season, maintenance and event prep weeks too.

## Design

When moving sets leaves the week under the floor, the Upper back + core day changes to Upper body,
which has two press slots and still rows. It is the step climbers already had (`addingPressing`).
A week that meets the floor keeps its day.

## Decisions

- Changing the template only in short weeks keeps the pack rotation in the other weeks. A second
  press slot in `complement-back-core-general` would have put it in every week.
- Pull + core has no change of its own. One changed day was enough in every week measured.

## Measured 2026-12-23

Mountaineering, 528 weeks: every season and level, gym and home, 2 to 6 days, 30 to 75 minutes.

| | Days written | Weeks with a changed day |
|---|---|---|
| Before | 147, all `pushPull` | 0 |
| After | 0 | 129 |

The 4.2 grid went from 1,049 generated days to 1,062, and its 13 mountaineering fallbacks are gone.
18 changed days repeat the same movements in the deload.

## Not checked

Hunting and fishing share the rotation and were not measured. The 4.3 sweep covers every family.
