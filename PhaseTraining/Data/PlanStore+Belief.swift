// PlanStore+Belief.swift — builds the belief page's model (backlog 2026-12
// user model 4.2). Read-only: nothing here writes the fit or the plan.

import Foundation

extension PlanStore {

    func beliefScreenModel(memory: TrainingMemory, now: Date = Date()) -> BeliefScreenModel {
        let inputs = strengthFitInputs(now: now)
        let events = inputs?.loadEvents ?? []
        let observations = inputs?.observations ?? []
        let adherence = AdherenceModel(history: sessionLikelihoodHistory(), travel: overrides.events,
                                       snapshots: pastPlans, sessions: sessionStore?.savedSessions ?? [],
                                       defaultMinutes: memory.sessionMinutes, now: now)
        return BeliefScreenModel(loadEvents: events,
                                 fit: UserModelStore(defaults: defaults).fit,
                                 observations: observations.count,
                                 qualifyingWeeks: StrengthRateFit.qualifyingWeeks(loadEvents: events),
                                 adherence: adherence, now: now,
                                 strengthObservations: observations,
                                 predictions: UserModelStore(defaults: defaults).predictions,
                                 usesImperial: memory.usesImperial)
    }
}
