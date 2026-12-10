# user-model 2.15: a drag carries the saved workout

Built by the lead. Files: `PhaseTraining/Data/PlanStore.swift` (`swap`),
`PhaseTraining/Data/WeekOverrides.swift`, `PlanStoreSeamsTests`,
`PlanStoreAutoReshuffleTests`. Slot A.

- A saved workout on a date is three entries in `WeekOverrides`: the routine
  id, the load refresh, and the planner day it displaced. `swap` moves all
  three between the two dragged days.
- Only a day the plan shows as a lift carries one. A missed day shows rest
  while its entry still sits there, because `replayAutoMoves` moves the
  composed day. Dragging the moved lift takes the entry from the missed day,
  then the 2.12 pin sets that day to rest.
- A saved workout turns whatever day it lands on into a lift. It stays put
  when the other day is an event or a day off, so a drag cannot hide a race.

Done: the new cases fail before the change; `PlanStoreSeamsTests` and
`PlanStoreAutoReshuffleTests` pass, with `WeekOverridesClearTests` and
`PlannerAttendancePlacementTests` as regressions.
