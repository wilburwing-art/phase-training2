// PlanStore+LiftTrend.swift — keeps the frozen lift-trend predictions
// current (backlog 2026-12 user model 1.6). The pure logic is in
// `LiftTrendScorecard.swift`.

import Foundation

extension PlanStore {

    /// 1.6: score open lift-trend predictions against logged sets, then
    /// (when `freeze`) freeze this week's. No-op until `sessionStore` is wired.
    func refreshLiftTrendPredictions(now: Date = Date(), freeze: Bool) {
        guard let sessionStore else { return }
        let sets = TwinInputs.sets(from: sessionStore.savedSessions)
            + TwinInputs.sets(from: importedSetsProvider())
        let store = UserModelStore(defaults: defaults)
        let isExcluded: (Date) -> Bool = { store.isExcluded($0) }
        let calendar = Calendar.current
        let current = store.predictions
        var next = LiftTrendPredictions.score(current, sets: sets, isExcluded: isExcluded, calendar: calendar)
        if freeze {
            next = LiftTrendPredictions.freeze(next, sets: sets, now: now,
                                               isExcluded: isExcluded, calendar: calendar,
                                               testResults: store.testResults)
        }
        if next != current { store.predictions = next }
    }
}
