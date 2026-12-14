# Brief: program quality 1.3, PlanArc forward projection

Item: `docs/PLAN-backlog-2026-12-program-quality.md` 1.3.
Built by the lead directly (one pure function and one test file).

## Files

- `PhaseTraining/Data/PlanArc.swift`: new `PlanArc.project`.
- `PhaseTrainingTests/PlanArcProjectionTests.swift` (new; run `xcodegen generate`).

Skill: `phase-training-periodization-model-no-auto-deload`.
Slot A: `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`, `DerivedData-A`.

## Design

```
project(snapshots:sessions:from:lastDeloadWeekStart:currentChoice:tones:testWeeks:weeks:calendar:) -> [ArcWeek]
```

Entry `i` covers the week `7 * i` days after `from`.

- Week 0 is what `generate` does this week: the stored `currentChoice` if any,
  else `signal(...) == .deload` mapped to `.applied` (or `.testWeek` when
  `testWeeks`), then `resolve(choice:tone:)`.
- Later weeks assume the planned week is kept. A week fires when the streak is
  at least `buildWeeksBeforeDeload`, the cooldown (`deloadCooldownWeeks`) has
  passed, and history plus projected weeks is at least 3 (the same guard as
  `signal`).
- After each week: `startsCooldown` resets the streak and the cooldown clock; a
  Recovery tone resets the streak only; anything else (Typical, Busy, Build, a
  declined week) adds one build week.
- No tones: deload at 0, 4, 8 after three build weeks; a new user's first
  deload is week 3.

The parameters beyond the backlog's `project(snapshots:from:weeks:calendar:)`
(sessions, last deload, stored choice, tones, test-week opt-in) are what
`signal` and `resolve` already read; without them week 0 could not equal what
the planner does.

## Done

`PlanArcProjectionTests`, `PlanArcTests`, `ArcDeloadWeekTests` pass.
