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
    /// No-op until `sessionStore` is wired, when the stored fit already falls
    /// in `now`'s training week, and while a fit is in flight. A below-gate
    /// result still writes (the prior with `strengthIsLearned == false`).
    ///
    /// 1.13: the grid search took 73 ms per call in an optimized build on the
    /// iPhone 17 Pro simulator (60 sessions over 120 days), over the 50 ms
    /// main-thread budget. Inputs are gathered here on the main thread (about
    /// 1 ms); the fit runs detached and the write comes back on the main
    /// actor. Await `strengthFitTask` to observe the write.
    ///
    /// 4.4: `force` (a correction was added or removed) cancels an in-flight
    /// fit and skips the same-week gate, so the fit reads the new corrections.
    func refreshStrengthFit(now: Date = Date(), force: Bool = false) {
        if force { cancelStrengthFit() }
        guard strengthFitTask == nil else { return }
        let store = UserModelStore(defaults: defaults)
        if !force, let fittedAt = store.fit?.fittedAt,
           fittedAt.startOfTrainingWeek() == now.startOfTrainingWeek() { return }
        guard let inputs = strengthFitInputs(now: now) else { return }
        let (observations, loadEvents) = inputs
        let calendar = Calendar.current
        strengthFitTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .utility) {
                StrengthRateFit.fit(observations: observations, loadEvents: loadEvents, calendar: calendar)
            }.value
            // `cancelStrengthFit` (erase, restore) runs on the main actor, so
            // this check and the write below cannot interleave with it.
            guard let self, !Task.isCancelled else { return }
            UserModelStore(defaults: self.defaults).fit = UserModelFit(
                fittedAt: now,
                strength: result.params,
                strengthIsLearned: result.isLearned,
                strengthFitnessDaysRange: result.fitnessDaysRange,
                strengthFatigueDaysRange: result.fatigueDaysRange)
            self.strengthFitTask = nil
        }
    }

    /// The weekly top sets and load events the fit reads, over the form
    /// window ending at `now`. Nil until `sessionStore` is wired.
    func strengthFitInputs(now: Date) -> (observations: [StrengthObservation], loadEvents: [QualityLoadEvent])? {
        guard let sessionStore else { return nil }
        let store = UserModelStore(defaults: defaults)
        // Top sets share the load's window. `QualityLoad.build` keeps only
        // the `FormModel.windowDays` days before `now`, so an older top set
        // would be fitted against days with no load at all.
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: -FormModel.windowDays,
                                   to: calendar.startOfDay(for: now)) ?? now
        let sets = (TwinInputs.sets(from: sessionStore.savedSessions)
            + TwinInputs.sets(from: importedSetsProvider()))
            .filter { $0.date >= cutoff && $0.date < now }
        let observations = StrengthRateFit.weeklyTopSets(sets: sets, isExcluded: { store.isExcluded($0) },
                                                         calendar: calendar)
        let loadEvents = QualityLoad.build(sessions: sessionStore.savedSessions,
                                           importedWorkouts: importedWorkoutsProvider(),
                                           sportLogs: sportLogStore?.entries ?? [],
                                           now: now)
        return (observations, loadEvents)
    }

    /// Drop an in-flight fit without writing it. The next
    /// `refreshStrengthFit` starts a new one (no fit was stored this week).
    func cancelStrengthFit() {
        strengthFitTask?.cancel()
        strengthFitTask = nil
    }
}
