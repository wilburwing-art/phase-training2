# Brief: user model 2.6, delete the unused miss writers

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.6. Slot A (UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Built by the lead; no new Swift files, no `xcodegen generate`.

Files: `PlanStore+MissedWorkoutAutopilot.swift`, `PlanStoreMissedWorkoutTests.swift`, `PlanStoreAutoReshuffleTests.swift`, `docs/schema/state-machines.md`, the `phase-training-rootview-deferred-deps-need-notify` skill.

## Design

1. Delete `applyMissedReshuffle` and `dismissMissed`. `commitMissedReshuffle` keeps one caller, so its `auto` flag goes and it always stamps the entry.
2. Entries with `auto == nil` still exist in stored logs, so the tests that refuse undo on them stay. They run the autopilot and then clear `auto`, which leaves the missing record as the only reason to refuse.
3. The two `dismissMissed` tests go with the method. `.userDismissed` is covered by the undo tests.
4. `consolidateMissed` waits on the Phase 0 "Consolidation" line.

Done: no Swift reference to either name; `PlanStoreMissedWorkoutTests` and `PlanStoreAutoReshuffleTests` pass.
