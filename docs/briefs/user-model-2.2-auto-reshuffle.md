# Brief: user model 2.2, auto-apply the missed reshuffle

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.2. Spec:
`PLAN-user-model.md` point 6 ("A missed lift day is reshuffled automatically
through `MissedWorkoutAutopilot.proposeReshuffle`, with a reason line on Week
and an undo there"). The Week reason line and the undo button are 2.3. This
item builds the logic and the stored undo record only.

Skill to load: `phase-training-planstore-mutation-seams-and-week-caps`.
Also read `swift-codable-added-field-breaks-old-payloads` before touching
`MissedWorkoutEntry`.

## Today

`CheckInMissedScreen.accept` (`Screens/WeeklyCheckIn/CheckInMissedScreen.swift:74`)
is the only caller of `applyMissedReshuffle`. A miss moves only when the user
opens the weekly check-in and taps the card.

## Design

### 1. `MissedWorkoutEntry` gains the undo record

`MissedWorkoutEntry` is already in `BackupEnvelope` (`pt_missed_workouts`)
and its key is swept by `PlanStore.clear()` and the `pt_` prefix wipe, so the
undo record lives on the entry and needs no new key.

Add to `Data/MissedWorkoutEntry.swift`:

```swift
/// Set when the foreground autopilot resolved this miss without a tap
/// (user model 2.2). nil on entries the user resolved in the check-in and on
/// every entry written before this build.
struct AutoResolution: Codable, Hashable {
    /// The moved DayPlan's id. nil when the autopilot logged a drop.
    var movedDayId: UUID?
    /// Set when the user undid the move. The entry's resolution then reads
    /// `.userDismissed`.
    var undoneAt: Date?
}
var auto: AutoResolution?
```

Optional, with `init` taking `auto: AutoResolution? = nil` so every existing
call site compiles unchanged. Old payloads decode with `auto == nil`
(synthesized Codable uses `decodeIfPresent` for optionals). Do not add a new
`MissResolution` case.

### 2. `PlanStore.autoApplyMissedReshuffles(now:)` in `PlanStore+MissedWorkoutAutopilot.swift`

```swift
@discardableResult
func autoApplyMissedReshuffles(now: Date = Date()) -> [MissedWorkoutEntry]
```

- `guard plan != nil, sessionStore?.active == nil else { return [] }`
- Take `pendingMissedWorkouts(now:)`, keep `kind == .lift` only (sport days
  stay in the check-in as today), sorted by date ascending.
- For each: `proposeMissedReshuffle(missedDate:now:)` against the current
  plan (re-proposed per day, since each move changes the plan).
  - diff non-nil: apply it through the same code as `applyMissedReshuffle`
    (factor a private helper so both share one path: apply, recordMiss,
    counter += 1, saveReshuffleCount), and record
    `auto = AutoResolution(movedDayId: <the .move edit's dayId>)`.
  - nil: `recordMiss(... resolution: .dropped ...)` with
    `auto = AutoResolution(movedDayId: nil)`. Same outcome as the check-in's
    accept-with-no-target today. No consolidation on this path.
- Return the entries written in this call (for tests and 2.3).
- `recordMiss` gains an `auto: AutoResolution? = nil` parameter.
- The 2-per-week cap stands: `proposeMissedReshuffle` already reads
  `weeklyReshuffleCap - midWeekReshuffleCount`, so the third miss in a week
  logs dropped.

### 3. `PlanStore.undoAutoReshuffle(entryId:now:) -> Bool`

Valid only when all hold, else return false and change nothing:
- the entry exists, `auto?.movedDayId != nil`, `auto?.undoneAt == nil`,
  resolution is `.reshuffledTo(to)`;
- `sessionStore?.active == nil`;
- the plan holds a day with `id == movedDayId` on the same day as `to`, and
  `to` is today or later (a passed target cannot be undone).

Then: `apply(propose([.move(dayId: movedDayId, toDate: entry.date)]))`, which
swaps the moved day back to the missed date and the rest day back to `to`.
Rewrite the entry: resolution `.userDismissed`, `auto.undoneAt = now`, keep
id, date and loggedAt. Refund one reshuffle (`max(0, count - 1)`,
`saveReshuffleCount(now:)`). The entry stays logged, so
`pendingMissedWorkouts` does not offer the date again and the next
foreground does not re-move it.

### 4. Foreground hook

`App/PhaseTrainingApp.swift`, the `.onChange(of: scenePhase)` `.active`
branch (about line 813): call `plan.autoApplyMissedReshuffles()` right after
`plan.refreshForCurrentWeek(memory:)` and before `applyRecovery`, inside an
`if memory.isOnboarded` guard. Comment why the order matters: the moved day
must be in place before recovery rebuilds future lift days.

Do not touch `CheckInMissedScreen`, `MissedWorkoutBanner` or `WeekScreen`
(2.3 owns them).

## Tests

New `PhaseTrainingTests/PlanStoreAutoReshuffleTests.swift`. Mirror the
setup in `PlanStoreMissedWorkoutTests` (isolated `UserDefaults` suite,
seeded plan and session store). Cases:
1. A missed Tuesday lift with a free Thursday rest (prior day rest) moves:
   the day id now sits on Thursday, an entry with `.reshuffledTo(Thu)` and
   `auto.movedDayId == id` is logged, counter is 1.
2. No valid target (all future days lift/protected or 4+ lift days) logs
   `.dropped` with `auto != nil, movedDayId == nil`; plan unchanged.
3. Cap: with `midWeekReshuffleCount == 2` the miss logs `.dropped`.
4. Two misses in one call: both resolved, processed oldest first, each
   against the updated plan.
5. Idempotent: a second call writes nothing and the plan is unchanged.
6. A missed sport day is left pending (no entry written).
7. Active session: nothing happens.
8. Undo: day id back on the missed date, rest back on the target,
   resolution `.userDismissed`, `undoneAt` set, counter refunded, and a
   following `autoApplyMissedReshuffles` writes nothing.
9. Undo refused when the target date has passed or the day id is gone.
10. An old-format `MissedWorkoutEntry` JSON (no `auto` key) decodes with
    `auto == nil`.

## Done

All pass, one class per run:
`PlanStoreAutoReshuffleTests`, `PlanStoreMissedWorkoutTests`,
`MissedWorkoutAutopilotTests`, `BackupManagerTests`,
`BackupCoordinatorTests`, `CloudBackupTests`, `EraseAllDataTests`,
`StoreResetTests`.

## Slot

Slot A: iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
This builder runs `xcodegen generate` (new test file). Full log to a file and
grep it with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`.
Do not commit.
