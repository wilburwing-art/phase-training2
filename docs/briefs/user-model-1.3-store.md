# Brief: user model 1.3, store, backup, erase

- Item: `docs/PLAN-backlog-2026-12-user-model.md` 1.3.
- Files: `PhaseTraining/Data/UserModel/UserModelStore.swift` (new), `PhaseTraining/Data/BackupManager.swift`, `PhaseTraining/Data/StrengthStandards.swift` (Codable on `CanonicalLift`), `PhaseTrainingTests/UserModelStoreTests.swift` (new).
- Skills: `phase-training-wipe-spans-userdefaults-and-sqlite`, `swift-codable-added-field-breaks-old-payloads`.
- Slot A (3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, DerivedData-A). Runs `xcodegen generate`.
- Done: `BackupManagerTests`, `EraseAllDataTests`, `BackupCoordinatorTests`, `CloudBackupTests`, `UserModelStoreTests` pass.

## Design

- `UserModelStore` is a struct over a `UserDefaults` with no in-memory cache. Every read decodes the key. With no cached array there is nothing for `BackupCoordinator.eraseAllData` to reset, and the `pt_` prefix sweep in `MemoryStore.wipeAllUserData` already removes all four keys. No new line in `eraseAllData`; `UserModelStoreTests` erases through the coordinator and checks each key.
- Payloads, first versions. Later items add fields as optionals:
  - `pt_user_model_fit`: `UserModelFit { fittedAt, strength: FormParams?, strengthIsLearned }`. Only strength is fitted (Phase 0, per-user fitting A). 1.4 adds its range fields.
  - `pt_user_model_corrections`: `[ModelCorrection { id, start, end, reason }]`, `CorrectionReason` = illness, injury, travel, loggingError. `covers(_:calendar:)` is day-inclusive at both ends.
  - `pt_lift_trend_predictions`: `[FrozenLiftPrediction { id, lift, frozenAt, mid, low, high, lastValue, actual?, scoredAt? }]`. 1.6 fills `actual`/`scoredAt`.
  - `pt_test_results`: `[TestResult { id, lift, date, weight, reps, e1RM, sessionId? }]`.
- `BackupEnvelope` v4: four fields with `decodeIfPresent` defaults (nil fit, empty arrays). Restore writes all four; a v3 file clears them, as every other destructive slice does. The keys join `touchedKeys` so a failed restore puts them back.
- Dates encode as seconds since 1970, same as `BackupManager`, so the bytes the store writes decode in the backup path.
