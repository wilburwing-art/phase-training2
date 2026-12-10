# user-model 2.16: a rebuild keeps the coach's edits

Built by the lead. Files: `PlanStore+EditOverrides.swift` (new, so
`xcodegen generate`), `PlanStore.swift`, `WeekOverrides.swift`,
`MiniPlanDiffCard.swift`, `PlanStoreSeamsTests`, `PlanStoreAutoReshuffleTests`.
Slot A.

- `PlanStore.applyAccepted` records the diff's edits in `WeekOverrides`, then
  calls `apply`. The autopilot keeps calling `apply`; `replayAutoMoves`
  already holds its moves.
- A move writes what a drag writes: `swap`'s override code is now `recordSwap`.
- A kind change pins the kind. A protected day becomes a light race event.
- The last decision wins: an accepted edit replaces the event, the day off or
  the saved workout on its day. A move carries the event along.
- Taking away a lift that had moved by itself pins the day it left to rest.
- Session minutes, sport titles and notes have no override field. Item 2.18.

Done: the new cases fail when `applyAccepted` only calls `apply`;
PlanStoreSeamsTests, PlanStoreAutoReshuffleTests, BackupManagerTests pass, with
PlannerAttendancePlacementTests, PlannerTests and WeekOverridesClearTests.
