// PlanStore+LiftTrend.swift — keeps the frozen lift-trend predictions
// current (backlog 2026-12 user model 1.6). The pure logic is in
// `LiftTrendScorecard.swift`.

import Foundation

extension PlanStore {

    /// 1.6: score open lift-trend predictions against logged sets, then
    /// (when `freeze`) freeze this week's. No-op until `sessionStore` is wired.
    /// 4.8: `reopening` picks scored predictions to clear first, so a
    /// correction change rescores them against the first clean set.
    func refreshLiftTrendPredictions(now: Date = Date(), freeze: Bool,
                                     reopening: ((FrozenLiftPrediction) -> Bool)? = nil) {
        guard let sessionStore else { return }
        let sets = TwinInputs.sets(from: sessionStore.savedSessions)
            + TwinInputs.sets(from: importedSetsProvider())
        let store = UserModelStore(defaults: defaults)
        let isExcluded: (Date) -> Bool = { store.isExcluded($0) }
        let calendar = Calendar.current
        let current = store.predictions
        let reopened = reopening.map { LiftTrendPredictions.reopen(current, where: $0) } ?? current
        var next = LiftTrendPredictions.score(reopened, sets: sets, isExcluded: isExcluded, calendar: calendar)
        if freeze {
            next = LiftTrendPredictions.freeze(next, sets: sets, now: now,
                                               isExcluded: isExcluded, calendar: calendar,
                                               testResults: store.testResults)
        }
        if next != current { store.predictions = next }
    }
}
