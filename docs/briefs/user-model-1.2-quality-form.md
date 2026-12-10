# Brief: user model 1.2, per-quality form

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.2.
- Files: `PhaseTraining/Data/FormModel.swift`, `PhaseTraining/Data/UserModel/QualityForm.swift` (new), `PhaseTrainingTests/QualityFormTests.swift` (new).
- Skill: none beyond `PLAN-user-model.md` part 2.
- Slot A (3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Runs `xcodegen generate`.
- Done: `FormModelTests`, `CounterfactualTests`, `QualityFormTests` pass.

## Design

- `FormParams { fitnessDays, fatigueDays, gain }`, `FormParams.prior` = 42/7/3. The three `FormModel` statics it replaces are deleted; no caller read them.
- `FormModel.form(events:at:params:calendar:)` defaults `params` to `.prior`, so `Counterfactual.swift:110` and `TwinScorecardSheet.swift:84` compile and score unchanged.
- The curve moves into `FormModel.form(hours:at:params:calendar:)` over (time, hours) pairs; the `ReadinessEvent` overload and `QualityForm` both call it.
- `QualityForm.form(events:at:params:calendar:) -> [Quality: QualityFormReading]`. One curve per quality over that quality's weighted minutes. A quality with no minutes in the window is absent. `params` carries fitted constants by quality; a quality missing from it runs on the prior and reads `isDefault == true`.
- `initialLoad` (0.5 h a day) stays shared by all three curves. A quality whose typical daily load sits well under that opens the window above neutral and drifts down; after 120 days the start state weighs `exp(-120/42)` ≈ 6% on fitness. Revisit if the belief page (3.x) shows aerobic or tissue form pinned above 0.5 for users with little of that load.
