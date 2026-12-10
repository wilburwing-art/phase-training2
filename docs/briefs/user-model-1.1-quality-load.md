# Brief: user model 1.1, quality load

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.1.
- Files: `PhaseTraining/Data/UserModel/QualityLoad.swift` (new), `PhaseTrainingTests/QualityLoadTests.swift` (new).
- Skill: `phase-training-generator-context-dead-and-broken-signals`.
- Slot A (3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Runs `xcodegen generate`.
- Done: `QualityLoadTests` passes.

## Design

- Inputs, window (`FormModel.windowDays`) and the `start < now` cut match `GeneratorContext.buildLoadEvents`.
- Dedup runs per quality: each source's day is split by weight first, then each quality takes the largest source. A lift in-app plus its Health copy stays one lift; a lift in-app plus a run only Health saw keeps both.
- Weights: lift = strength 1.0, tissue 0.5. Sport classes: endurance (aerobic 1.0), tissueAndAerobic for climbing and skiing (tissue 1.0, aerobic 0.5), strength sports (lift weights), mixed for court, field, combat and board sports (aerobic 0.7, tissue 0.5), light for yoga, pilates, golf, general fitness (0.3 each). Off-catalog slugs fall to mixed.
- Health imports carry only `WorkoutKind`: strength = lift, cardio = endurance, sport = mixed.
- The class weights are first-pass priors chosen here, with no source behind them. Revisit when an aerobic or tissue outcome exists (PLAN-user-model.md part 3).
