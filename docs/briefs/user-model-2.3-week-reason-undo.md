# Brief: user model 2.3, Week reason and undo, check-in misses read-only

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.3. Spec:
`PLAN-user-model.md` point 6 and the Phase 0 "Adherence into the planner"
answer: no confirm cards; the reason shows on Week with an undo; Today shows
the session. 2.2 built the logic (`autoApplyMissedReshuffles`,
`undoAutoReshuffle`, `MissedWorkoutEntry.auto`). Read
`docs/briefs/user-model-2.2-auto-reshuffle.md` first.

Skills to load: `phase-training-rootview-deferred-deps-need-notify`,
`phase-training-xcuitest-recipe`, `phase-training-tab-time-horizon-rule`.

## Why the RootTabView call is part of this item

`PhaseTrainingApp`'s `scenePhase == .active` hook calls
`autoApplyMissedReshuffles()`, but `planStore.sessionStore` is wired later,
in `RootTabView`'s `.task` (`RootTabView.swift:146`). On a cold launch the
hook can run first; `pendingMissedWorkouts` then returns `[]` (its guard
needs `sessionStore`) and the miss stays pending until the next foreground.
The UI tests below launch cold, so they would see no auto move.

## Design

### 1. PlanStore read helpers (`Data/PlanStore+MissedWorkoutAutopilot.swift`)

```swift
/// An automatic move still standing in the plan (user model 2.3).
struct AutoMove: Equatable {
    let entryId: UUID
    let movedDayId: UUID
    let from: Date      // the missed date (entry.date)
    let to: Date        // where the day sits now
    let canUndo: Bool   // canUndoAutoReshuffle(entryId:now:)
}

/// Keyed by the moved DayPlan's id. Only entries with `auto.movedDayId`,
/// `auto.undoneAt == nil`, resolution `.reshuffledTo(to)`, and a plan day
/// with that id on the same day as `to`.
func autoMoves(now: Date = Date()) -> [UUID: AutoMove]

/// The guard half of `undoAutoReshuffle`, shared: entry exists, un-undone
/// auto move, no active session, moved day on `to`, `to` today or later.
func canUndoAutoReshuffle(entryId: UUID, now: Date = Date()) -> Bool
```

Refactor `undoAutoReshuffle` to call `canUndoAutoReshuffle` for its guards so
the button and the action cannot disagree. Behavior of `undoAutoReshuffle`
does not change (its existing tests must still pass).

```swift
/// What the check-in's missed step lists (user model 2.3).
struct CheckInMisses {
    /// Entries the autopilot wrote (`auto != nil`, moved, dropped or undone)
    /// whose date falls inside the current plan's first..last day, oldest first.
    var resolved: [MissedWorkoutEntry]
    /// `pendingMissedWorkouts(now:)`: sport days, plus a lift day the
    /// autopilot has not reached (active session).
    var pending: [DayPlan]
    var isEmpty: Bool { resolved.isEmpty && pending.isEmpty }
}
func checkInMisses(now: Date = Date()) -> CheckInMisses
```

Entries the user resolved in the old check-in (`auto == nil`) are not listed.

### 2. Cold-launch auto-apply (`App/RootTabView.swift`)

In the `.task`, after `guard memoryStore.isOnboarded` and before
`planStore.applyRecovery(...)`: `planStore.autoApplyMissedReshuffles()`, with
a one-line comment (same order reason as the foreground hook: the moved day
must be in place before recovery rebuilds future lift days; this covers the
cold launch, where the scene hook can run before `sessionStore` is wired).
It is idempotent, so running in both places is safe.

Rewrite the stale comment at about line 198: it says the Today missed banner
reads `pendingMissedWorkouts()`. There is no Today banner; say the check-in's
missed step and the Week rows read state derived from `sessionStore`.

### 3. `CheckInMissedScreen` read-only

- Drop `MissedWorkoutBanner`, `accept`, `consolidate`, the alert, the
  `consolidationDecline` / `showConsolidationNoop` state and the
  `memoryStore` environment object if unused.
- Body: `planStore.checkInMisses()`. One row per resolved entry, then one per
  pending day. Plain text rows (no buttons), styled like the old banner
  header (icon `calendar.badge.exclamationmark`, `.body` title, `.monoXS`
  detail, `Color.surface` card with `Color.line` border). Each row
  `.accessibilityElement(children: .combine)` and identifier
  `checkin-missed-row-<n>` (n counts across both lists).
- Title line: "Missed <Weekday>'s <title>" (`plannedTitle ?? kind.label`).
- Detail line:
  - auto move standing: "Moved to <Weekday>. Undo on the Week tab."
    (drop the undo hint when `canUndo` is false: "Moved to <Weekday>.")
  - auto move undone: "Moved to <Weekday>, then put back."
  - auto drop: "Not moved this week, so it stays skipped."
  - pending sport day: "Sport days stay where they are."
  - pending lift day: "Moves after your workout ends."
- Title "Last week." stays. Subtitle: "What changed after missed days."
  `nextLabel` "Continue" always.
- Rewrite the header comment: the screen writes nothing; the foreground
  autopilot (`autoApplyMissedReshuffles`, from `PhaseTrainingApp` and
  `RootTabView`) is now the writer of lift misses; undo lives on Week.
  Pending sport misses are listed and not logged (as "Skip for now" did
  before); detection reads only the current plan, so they leave the list
  when the week rolls over.

### 4. `WeeklyCheckInFlow` gate

Replace the three `planStore.pendingMissedWorkouts().isEmpty` reads
(`WeeklyCheckInFlow.swift:164`, `:217`, `:236`) with
`planStore.checkInMisses().isEmpty`, so the step shows when the week has
auto moves or drops to read.

### 5. Week rows (`Screens/WeekScreen.swift`)

- In `content(plan:)`, read `let moves = planStore.autoMoves()` once.
- `DraggableDayRow` / `DayRow` gain `moveReason: String? = nil`; `DayRow`
  shows it in place of `DayReason.line(for:)` when set (same font, colour,
  line limit) and the accessibility summary uses it.
  Text: "Moved from <Weekday>, missed".
- In the `ForEach`, wrap the row in an `HStack(spacing: 6)`: the
  `DraggableDayRow` keeps `.accessibilityIdentifier("week-day-row-\(idx)")`
  on itself (not on the HStack: a container identifier replaces child ids,
  xcuitest-swiftui-gotchas #1), and when `moves[day.id]?.canUndo == true` an
  "Undo" button follows it, styled like the `MoveBanner` "Re-plan week" pill
  but `Color.surface` with a `Color.line` border, identifier
  `week-undo-move-\(idx)`, accessibility label
  "Undo move, put <title> back on <Weekday>". The `.frame(height: rowH)`
  goes on the HStack.
- Action: `planStore.undoAutoReshuffle(entryId:)`, then a light haptic.
  No confirm dialog (the undo is itself the reversal).
- Today: no change. Confirm `TodayScreen` holds no missed-workout copy.

### 6. Delete `Screens/MissedWorkoutBanner.swift`

After step 3 nothing calls it. Fix the comment in
`Screens/DetectedActivityBanner.swift:6` that names it ("mirroring the
MissedWorkoutBanner pattern"): describe the pattern without the name.
Run `xcodegen generate` (file removed, files added).

Leave `PlanStore.consolidateMissed`, `shouldOfferConsolidation` and
`consolidateWeek` in place: they lose their UI caller here, and whether
the autopilot should consolidate or the code should go is a Phase 0 owner
line the lead adds.

## Tests

Unit, in `PhaseTrainingTests/PlanStoreAutoReshuffleTests.swift` (reuse its
helpers):
1. `autoMoves` maps the moved day id to from/to with `canUndo` true; empty
   after undo; `canUndo` false once `now` passes the target.
2. `autoMoves` ignores a check-in (non-auto) reshuffle entry and an auto drop.
3. `checkInMisses` lists an auto move, an auto drop and an undone move in
   the plan week, oldest first; leaves out a non-auto entry and an auto
   entry dated before the plan's first day; `pending` holds a missed sport day.
4. `canUndoAutoReshuffle` agrees with `undoAutoReshuffle` on each refusal
   case already in `test_undo_refused*` (assert both).

UI (`PhaseTrainingUITests`):
- `ConsolidateFlowTests.test_missedWorkout_offersConsolidateInCheckIn_andConsolidatesWeek`
  becomes `test_missedWorkout_autoDropsAndCheckInListsItReadOnly`: launch
  with the existing seed (past missed push, 4 lifts, so the autopilot drops
  it). Week shows 4 lift days. Open the check-in: `checkin-missed-row-0`
  exists and its label contains "stays skipped"; no `missed-banner-*`
  button exists. Close; week still shows 4 lift days. Update the class doc
  comment. `test_addLiftWorkout_convertsRestDayToLift` unchanged.
- New `PhaseTrainingUITests/AutoMoveUndoUITests.swift` with a new seed
  `--seed-missed-move-demo` in `PhaseTrainingApp.swift` (next to
  `seedMissedConsolidationDemo`, same helpers, DEBUG-only like it):
  `lift(-2, .push), rest(-1), lift(0, .pull), rest(1), rest(2), lift(3, .legs), rest(4)`.
  Three lifts, so no drop rule; the only valid rest target is +2 (its prior
  day is rest). Test: launch with `--ui-test-onboarded --ui-test-reset
  --seed-missed-move-demo --seed-ski-primary`; Week tab;
  `week-undo-move-4` exists and `week-day-row-4` label contains "Moved from";
  tap Undo; `week-undo-move-4` gone and row 4 label contains ", REST,";
  row 0 label contains ", LIFT,". If applyRecovery or refresh changes the
  seeded day ids so the move never shows, stop and report it with the row
  labels (do not loosen the test).
- `MoveBannerUITests` must still pass unchanged (its seed now auto-drops the
  past push on launch).

## Done

Each class green, one class per run, full log to a file, grepped with
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`:
`PlanStoreAutoReshuffleTests`, `PlanStoreMissedWorkoutTests`,
`ConsolidateFlowTests`, `MoveBannerUITests`, `AutoMoveUndoUITests`.
UI classes run with `-only-testing:PhaseTrainingUITests/<Class>`.

## Slot

Slot A: iPhone 17 Pro, UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
This builder runs `xcodegen generate`. Do not commit.
