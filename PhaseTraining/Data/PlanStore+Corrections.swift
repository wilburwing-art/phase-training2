// PlanStore+Corrections.swift — "That week was off" (backlog 2026-12 user
// model 4.4). The user's corrections live in `UserModelStore.corrections`;
// every fit reads them through `isExcluded`. Adding or removing one forces a
// strength refit. Neither regenerates the plan: the adherence model is
// rebuilt on the next generate.

import Foundation

extension PlanStore {

    /// Store a correction over `start...end` (swapped if reversed) and refit.
    func addCorrection(start: Date, end: Date, reason: CorrectionReason, now: Date = Date()) {
        let store = UserModelStore(defaults: defaults)
        store.corrections.append(ModelCorrection(start: min(start, end), end: max(start, end), reason: reason))
        refreshStrengthFit(now: now, force: true)
    }

    /// Delete the correction with `id` and refit.
    func removeCorrection(id: UUID, now: Date = Date()) {
        let store = UserModelStore(defaults: defaults)
        store.corrections.removeAll { $0.id == id }
        refreshStrengthFit(now: now, force: true)
    }
}
