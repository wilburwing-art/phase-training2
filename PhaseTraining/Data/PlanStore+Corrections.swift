// PlanStore+Corrections.swift — "That week was off" (backlog 2026-12 user
// model 4.4). The user's corrections live in `UserModelStore.corrections`;
// every fit reads them through `isExcluded`. Adding or removing one forces a
// strength refit and rescores the lift-trend predictions it touches (4.8).
// Neither regenerates the plan: the adherence model is rebuilt on the next
// generate.

import Foundation

extension PlanStore {

    /// Store a correction over `start...end` (swapped if reversed) and refit.
    /// A prediction scored on a day the correction covers is rescored against
    /// the first clean set after its freeze.
    func addCorrection(start: Date, end: Date, reason: CorrectionReason, now: Date = Date()) {
        let store = UserModelStore(defaults: defaults)
        let correction = ModelCorrection(start: min(start, end), end: max(start, end), reason: reason)
        store.corrections.append(correction)
        refreshStrengthFit(now: now, force: true)
        refreshLiftTrendPredictions(now: now, freeze: false) { p in
            p.scoredAt.map { correction.covers($0) } ?? false
        }
    }

    /// Delete the correction with `id` and refit. A prediction whose scoring
    /// window (freeze to scored set) overlaps the deleted range is rescored,
    /// since a set on a day that range hid may now come first.
    func removeCorrection(id: UUID, now: Date = Date()) {
        let store = UserModelStore(defaults: defaults)
        let removed = store.corrections.filter { $0.id == id }
        store.corrections.removeAll { $0.id == id }
        refreshStrengthFit(now: now, force: true)
        guard !removed.isEmpty else { return }
        let calendar = Calendar.current
        refreshLiftTrendPredictions(now: now, freeze: false) { p in
            guard let scoredAt = p.scoredAt else { return false }
            let windowStart = calendar.startOfDay(for: p.frozenAt)
            let windowEnd = calendar.startOfDay(for: scoredAt)
            return removed.contains {
                calendar.startOfDay(for: $0.start) <= windowEnd && calendar.startOfDay(for: $0.end) >= windowStart
            }
        }
    }
}
