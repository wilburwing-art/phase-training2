# user model 1.16: adherence drops trip days

Backlog: `docs/PLAN-backlog-2026-12-user-model.md` item 1.16.

## Problem

`AdherenceModel` reads no travel. A planned lift or sport day missed while
out of town counts against its weekday, slot and block week, so a week-long
trip over a 6-sample slot can open a weak slot by itself, and the placement
pass (2.1) would move sessions off it. `SessionLikelihoodEngine` prices
travel on its own factor; the adherence model should describe home weeks.

## Design

- `AdherenceModel.init` gains `travel: [WeekEvent] = []`. Only `.outOfTown`
  events count; other kinds are ignored.
- A planned day whose start-of-day matches an `.outOfTown` event's
  start-of-day (in the passed calendar) is dropped before sampling: no
  sample at all, whether it happened or was missed.
- Dropped from the pooled rate too. Reason: the weak gate compares a slot
  against the pooled rate, and the reason string reads "h of n happened ...
  against H of N overall"; both should count the same population (home
  days). Slot, weekday and block-week sample sums keep equalling the pooled
  count. The engine's travel factor covers trip days on its own.
- `FleetReplay.userModel` passes `h.travelEvents`. The recovery test already
  drops travel days through `keepDay`, so its numbers do not move.

## Files

- `PhaseTraining/Data/UserModel/AdherenceModel.swift`
- `PhaseTrainingTests/AdherenceModelTests.swift`
- `PhaseTrainingTests/Fleet/FleetReplay.swift`

No new files, no `xcodegen generate`.

## Done

- New `AdherenceModelTests` case: six missed long Thursday lifts, all on
  trip days, against the strong base. Without travel the slot is weak; with
  the trip events it has no samples and `weakSlots()` is empty; pooled
  counts exclude them; a non-travel event on the same day drops nothing.
- `AdherenceModelTests` and `FleetAdherenceRecoveryTests` pass.

## Slot

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Built by the lead directly (three files, under an hour).

## Out of scope

The app keeps only the current week's `WeekOverrides`, so past trip days are
not on record for the app-side callers (2.1, 4.2). Filed as 1.17.
