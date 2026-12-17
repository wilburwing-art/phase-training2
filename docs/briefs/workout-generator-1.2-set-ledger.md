# Workout generator 1.2: weekly set ledger

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.2.

Files: `PhaseTraining/Data/SetLedger.swift` (new), `PhaseTrainingTests/SetLedgerTests.swift` (new).
Skill: `phase-training-generator-context-dead-and-broken-signals` (bridge slugs with `MuscleBucket.bucket(forSlug:)`).
Slot A. This session runs `xcodegen generate`. Must pass: `SetLedgerTests`.

## Rules

- One hard set adds the highest role per bucket: primary 1, secondary 0.5, stabilizer 0. Two primary slugs in one bucket add 1.
- Pattern groups count whole sets. A movement tagged in two groups counts in both. Push and pull reuse `SportSeasonGenerator.pushPatterns` and `SessionMix.pullPatterns`, so the ledger agrees with the balance rules. Core and carry reuse `MovementCategory.core`. Olympic lifts count as hinge only when tagged `hip-hinge`.
- Planned rows: lift days only. The top of the RPE range decides ("6-7" counts, "5-6" does not). No RPE counts, because 2,174 of 2,222 written routine rows state none.
- Logged sets: done working sets. More than 3 reps in reserve (RPE under 7) does not count. No effort logged counts.
- Only strength and power movements count. Endurance, mobility, drills, agility, speed, plyometric and prehab rows carry muscle tags but are not hard sets. An unknown modality counts.
- A lift day pinned to a routine has no generated workout, so its rows come from the routine.
- The caller picks the week of logged sessions. The ledger reads no clock.

Nothing in the app reads the ledger yet; 1.6 and 3.5 do.
