# Brief: user model 2.4, CNS relocation moves by date

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.4. Skill: `phase-training-planner-add-a-rule-pass`. Slot A. Built by the lead; no new files, no `xcodegen generate`.

Files: `CNSBudgetEngine.swift`, `Planner.swift`, `CNSBudgetTests.swift`, `PlannerTests.swift`.

## Design

1. A relocation moves the session to the rest day's date and leaves rest on its old date. `days` stays in date order and the session keeps its `id`.
2. `Planner.generate` finds demotions by date, so a real move would read as a demotion and cost a lift. The loop now skips a vacated day whose lift `id` is still in the week.
3. Landing days: unprotected free rest, off unavailable days, outside event buffers, no saved workout (`Planner.freeDayRule`, shared with attendance placement), plus the two days before a peak date. A day this engine gave up can take a lift back.
4. Protected lifts are never moved or demoted. The old swap changed no dates, so a pinned run kept its days; enforcing it by date would have removed the user's own booking.
5. A move that keeps the written session order is preferred.
6. No rule reads today's date. A clock rule would pick a different layout on a later rebuild in the same week.

No `Planner.version` bump.
