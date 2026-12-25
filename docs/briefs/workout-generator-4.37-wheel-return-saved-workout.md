# 4.37 The wheel's return when the moved lift was a saved workout

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 4.37.
Builder: builder-heavy. Skill: `phase-training-planner-add-a-rule-pass` (skim).

## Defect
`settle` moves the lift's saved workout and session details from the missed day
to the lift's new day. `dropMovedLiftPins` takes back the day pins and leaves
both there. The saved workout makes the new day a lift, so the missed-lift move
cannot replay onto it, and the missed day is dealt its lift again.

## Design
1. `settle` and `pinMovedLifts` report what they moved: for each lift, the day it
   went `to`, and the day its saved workout and its details each came from (nil
   when there were none, or they were on `to` already). `keepMovedLifts` returns
   that beside the pins. `scheduleSavedWorkout` still ignores the result.
2. New optional field on `DisplacedPlan` that keeps those entries (a small
   Codable, Hashable struct next to `MovedLiftPin`). It must be Optional, as the
   others are. `displace` writes it, nil when empty.
3. `MovedLiftPin` gets an optional saved workout id, filled by
   `movedLiftPin(on:)`. The `unchanged` check then also sees a saved workout the
   user put on, or took off, a pinned day while the wheel was away. That counts as
   an edit, so the pins stay and `restored` rests (4.30 behavior).
4. In `dropMovedLiftPins`, after the kept branch and with the pins going back,
   move the saved workout now on `to` (with its refresh and its own stash, by
   `savedWorkout(on:)` and `setSavedWorkout`) to the day it came from. Same for the
   details. Move what `to` holds now, so a later refresh or a new length goes with it.
5. Take the kept branch too when the saved workout's old day cannot take it back:
   that day is neither `restored` nor one of the unchanged pins. A drag of the
   wheel's workout off the missed day does this (4.34), when the week was dealt
   anew after it.

`switchWorkout` clears `restored`'s own saved workout before it calls
`dropMovedLiftPins`, so a write back to that day survives. Keep that order.

## Files
- `PhaseTraining/Data/PlanStore+EditOverrides.swift`
- `PhaseTraining/Data/PlanStore+TodayWorkoutSwitch.swift`
- `PhaseTraining/Data/WeekOverrides.swift`
- `PhaseTrainingTests/PlanStoreAutoReshuffleTests.swift`
- `docs/schema/codable-models.md`, only through `bash scripts/schema/gen_docs.sh`

## Tests
Write them first and record which fail before the fix.
- A lift that holds a saved workout and moved once, and one that moved twice, with
  the wheel on each day it left. The routine on the wheel differs from the moved
  one. The return and a rebuild give the kinds and titles from before the wheel, and
  `customRoutineByDate`, `dayOverrides` and `detailsByDate` equal those from before.
- The same with a length set by a coach edit before the miss. Undo of the move
  after the return keeps that length on the missed day through a rebuild.
- While the wheel is away: a focus on another day; a different saved workout put on
  the moved lift's day; the wheel's workout dragged to each later day, with and
  without a profile change. Each keeps the planned lift count after the return
  and a rebuild, and the moved saved workout stays in the week unless replaced.
- A stash from before this change (no new keys) decodes.

## Probe, do not fix
With a throwaway test: the saved workout on the missed day was itself picked on the
wheel (so that day already has a stash), the lift moved, and the wheel then puts
another saved workout on the missed day. `displace` returns early and pins nothing.
Report what the week shows after a rebuild and after the return. Delete the test.

## Done
PlanStoreAutoReshuffleTests, PlannerAttendancePlacementTests, PlanStoreSeamsTests,
WeekOverridesClearTests, BackupManagerTests, BackupCoordinatorTests, CloudBackupTests
pass, and `bash scripts/schema/gen_docs.sh --check` exits 0.

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Boot it
first with `xcrun simctl bootstatus <UDID> -b`. This builder runs
`xcodegen generate` once at the start. Do not commit.
