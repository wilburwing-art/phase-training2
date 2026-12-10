# user-model 2.17: a drag carries the focus chip

Built by the lead. Files: `PhaseTraining/Data/PlanStore+EditOverrides.swift`
(`recordSwap`), `PhaseTraining/Data/WeekOverrides.swift`, `PlanStoreSeamsTests`,
`PlanStoreAutoReshuffleTests`. Slot A.

- The focus lives only on the date's pin (`DayKindOverride.lift`), so each
  side's new pin takes the focus from the other day's old pin. Both are read
  before either is written.
- A lift that moved by itself still has its pin on the missed day, which the
  plan shows at rest. Dragging it takes the focus from there, the same lookup
  2.15 uses for a saved workout.

Done: the new cases fail before the change; `PlanStoreSeamsTests` and
`PlanStoreAutoReshuffleTests` pass, with `PlannerTests` and
`WeeklyCoachIntentTests` as regressions.
