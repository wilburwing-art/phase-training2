// PlanStore+StrengthFit.swift — refits the per-user strength fitness and
// fatigue constants once a training week (backlog 2026-12 user model 1.9).
// The pure fit is in `StrengthRateFit.swift`.

import Foundation

extension PlanStore {

    /// 1.9: fit the strength constants and store them in `UserModelStore.fit`.
    /// Called from `refreshForCurrentWeek`, right after the weekly lift-trend
    /// freeze; `captureRolloverIfNeeded` also runs from `init`, before
    /// `sessionStore` is wired, so a hook there would never fit.
    ///
    /// No-op until `sessionStore` is wired, and when the stored fit already
    /// falls in `now`'s training week. A below-gate result still writes (the
    /// prior with `strengthIsLearned == false`).
    func refreshStrengthFit(now: Date = Date()) {
        guard let sessionStore else { return }
        let store = UserModelStore(defaults: defaults)
        if let fittedAt = store.fit?.fittedAt,
           fittedAt.startOfTrainingWeek() == now.startOfTrainingWeek() { return }
        // Top sets share the load's window. `QualityLoad.build` keeps only
        // the `FormModel.windowDays` days before `now`, so an older top set
        // would be fitted against days with no load at all.
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: -FormModel.windowDays,
                                   to: calendar.startOfDay(for: now)) ?? now
        let sets = (TwinInputs.sets(from: sessionStore.savedSessions)
            + TwinInputs.sets(from: importedSetsProvider()))
            .filter { $0.date >= cutoff && $0.date < now }
        let loadEvents = QualityLoad.build(sessions: sessionStore.savedSessions,
                                           importedWorkouts: importedWorkoutsProvider(),
                                           sportLogs: sportLogStore?.entries ?? [],
                                           now: now)
        let result = StrengthRateFit.fit(sets: sets, loadEvents: loadEvents,
                                         isExcluded: { store.isExcluded($0) })
        store.fit = UserModelFit(fittedAt: now,
                                 strength: result.params,
                                 strengthIsLearned: result.isLearned,
                                 strengthFitnessDaysRange: result.fitnessDaysRange,
                                 strengthFatigueDaysRange: result.fatigueDaysRange)
    }
}
