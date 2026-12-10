# Brief: user model 2.5, coach context tells automatic misses apart

Backlog item: `docs/PLAN-backlog-2026-12-user-model.md` 2.5. Slot A. Built by the lead; no new Swift files, no `xcodegen generate`.

Files: `MissedWorkoutEntry.swift`, `CoachContext.swift`, `CoachContextTests.swift`.

## Design

`MissedWorkoutEntry.coachSummary` replaces `entry.resolution.summary` at the one reader, the MISSED WORKOUTS block.

1. `auto` nil: `resolution.summary`, unchanged.
2. `auto.undoneAt` set: "auto move undone by user". Checked first, because undo rewrites the resolution to `.userDismissed`.
3. `.reshuffledTo`: "moved automatically to <day>". `.dropped`: "dropped automatically".
4. Any other resolution with `auto` set has no writer today and falls back to `resolution.summary`.

Done: `CoachContextTests` passes with one new case per line.
