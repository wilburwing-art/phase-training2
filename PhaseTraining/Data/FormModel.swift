// FormModel.swift — fitness-fatigue "form" for 2a (PLAN-next-gen.md, 1b split).
//
// PURE. A Banister / performance-management model over daily training load:
//
//   load[d]    = hours trained on day d (0 on a day with nothing)
//   fitness'   = fitness + (load - fitness) * (1 - exp(-1 / 42))
//   fatigue'   = fatigue + (load - fatigue) * (1 - exp(-1 / 7))
//   form(day)  = 1 / (1 + exp(-3 * (fitness - fatigue) / (fitness + 0.1)))
//
// read at the START of the day, before anything logged that day. Fatigue
// decays six times faster than fitness, so dropping a session in the last few
// days before a target day RAISES form there, and dropping an old one lowers
// it. That is the property `ReadinessSignal` cannot express.
//
// Two numbers, two jobs (Wilbur, 2026-09-26). `ReadinessSignal` stays the
// "how trained are you" axis that sizes sets and caps RPE in the generator;
// nothing here feeds the generator. Form is what 2a's "skip Tue and Saturday
// goes from X to Y" reads. Same constants as eval-rig's fleet truth
// (src/fleet/readiness.ts), which are the textbook 42/7 defaults; the fleet
// therefore checks this implementation, not whether 42/7 fits real lifters.
// That is the in-app review's job. The constants live in `FormParams` so the
// user model (PLAN-user-model.md part 2) can run one curve per quality and
// swap in fitted strength constants; every existing caller stays on `.prior`.

import Foundation

/// The three constants of one fitness-fatigue curve. `prior` is the
/// textbook 42/7 days with gain 3 that every curve starts on; per-user fits
/// (user model 1.4) replace it for one quality at a time.
struct FormParams: Codable, Equatable, Hashable, Sendable {
    var fitnessDays: Double
    var fatigueDays: Double
    var gain: Double

    static let prior = FormParams(fitnessDays: 42, fatigueDays: 7, gain: 3)
}

enum FormModel {

    /// Starting fitness and fatigue, in hours a day: about four hours a week,
    /// so a window opens near neutral form rather than at zero fitness.
    static let initialLoad = 0.5
    /// History read before the target day. Long enough that the 42-day
    /// fitness term has mostly forgotten `initialLoad`.
    static let windowDays = 120

    static func form(fitness: Double, fatigue: Double, params: FormParams = .prior) -> Double {
        1 / (1 + exp(-params.gain * (fitness - fatigue) / (fitness + 0.1)))
    }

    /// Form at the start of `date`'s day from events before that day. Events
    /// on or after the day are ignored; several events on one day add up.
    /// Nil when no event falls inside the window.
    static func form(events: [ReadinessEvent], at date: Date,
                     params: FormParams = .prior,
                     calendar: Calendar = .current) -> Double? {
        form(hours: events.map { ($0.startTime, $0.duration / 3600) },
             at: date, params: params, calendar: calendar)
    }

    /// Same curve over (time, hours) pairs. Shared with `QualityForm`, which
    /// feeds one quality's minutes at a time.
    static func form(hours: [(date: Date, hours: Double)], at date: Date,
                     params: FormParams = .prior,
                     calendar: Calendar = .current) -> Double? {
        let target = calendar.startOfDay(for: date)
        guard let first = calendar.date(byAdding: .day, value: -windowDays, to: target) else { return nil }

        var hoursByDay: [Date: Double] = [:]
        for (time, h) in hours {
            let day = calendar.startOfDay(for: time)
            guard day >= first, day < target else { continue }
            hoursByDay[day, default: 0] += h
        }
        guard !hoursByDay.isEmpty else { return nil }

        let fitnessK = 1 - exp(-1 / params.fitnessDays)
        let fatigueK = 1 - exp(-1 / params.fatigueDays)
        var fitness = initialLoad
        var fatigue = initialLoad
        var day = first
        while day < target {
            let load = hoursByDay[day] ?? 0
            fitness += (load - fitness) * fitnessK
            fatigue += (load - fatigue) * fatigueK
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return form(fitness: fitness, fatigue: fatigue, params: params)
    }
}
