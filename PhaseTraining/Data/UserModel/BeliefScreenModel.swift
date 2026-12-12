// BeliefScreenModel.swift — what the belief page shows (PLAN-user-model.md
// part 8, backlog 2026-12 user model 4.2).
//
// PURE. Form per quality, the recovery constants and where they came from,
// and the adherence cuts, each with the plain-language reason the page prints.
// Every input, `now` and the calendar are passed in; nothing persists.

import Foundation

struct BeliefScreenModel: Equatable {
    enum Source: Equatable { case learned, defaultPrior }

    struct FormRow: Equatable {
        let quality: Quality
        /// Nil: no load for this quality in the 120-day window.
        let value: Double?
        /// `.learned` only for strength when the fit cleared its gate.
        let source: Source
        /// Days in the load events with minutes for this quality.
        let loadDays: Int

        var word: String {
            guard let value else { return "No logged load" }
            if value < 0.45 { return "Tired" }
            if value > 0.55 { return "Fresh" }
            return "Neutral"
        }
    }

    struct Recovery: Equatable {
        let fitnessDays: Double
        let fatigueDays: Double
        let fitnessRange: ClosedRange<Double>?
        let fatigueRange: ClosedRange<Double>?
        let isLearned: Bool
        let observations: Int
        let qualifyingWeeks: Int

        var detail: String {
            if isLearned {
                return "Learned from \(observations) top sets over \(qualifyingWeeks) weeks."
            }
            return "Default until \(StrengthRateFit.minQualifyingWeeks) weeks with "
                + "\(StrengthRateFit.minStrengthDaysPerWeek)+ lift days and "
                + "\(StrengthRateFit.minObservations) main-lift top sets. "
                + "So far: \(qualifyingWeeks) weeks, \(observations) top sets."
        }
    }

    enum AdherenceStatus: Equatable { case kept, faded, tooFew }

    struct AdherenceRow: Equatable {
        let label: String
        let rate: AdherenceModel.Rate
        let status: AdherenceStatus
        let reason: String
    }

    let form: [FormRow]
    let recovery: Recovery
    let pooled: AdherenceModel.Rate
    let weekdays: [AdherenceRow]
    let lengths: [AdherenceRow]
    let weakSlots: [AdherenceModel.WeakSlot]

    var isColdStart: Bool { form.allSatisfy { $0.value == nil } && pooled.samples == 0 }

    init(loadEvents: [QualityLoadEvent], fit: UserModelFit?, observations: Int,
         qualifyingWeeks: Int, adherence: AdherenceModel, now: Date, calendar: Calendar = .current) {
        let learnedStrength: FormParams? = fit?.strengthIsLearned == true ? fit?.strength : nil
        let params: [Quality: FormParams] = learnedStrength.map { [.strength: $0] } ?? [:]
        let readings = QualityForm.form(events: loadEvents, at: now, params: params, calendar: calendar)
        form = Quality.allCases.map { quality in
            FormRow(quality: quality,
                    value: readings[quality]?.value,
                    source: params[quality] != nil ? .learned : .defaultPrior,
                    loadDays: loadEvents.filter { ($0.minutes[quality] ?? 0) > 0 }.count)
        }

        if let learnedStrength, let fit {
            recovery = Recovery(fitnessDays: learnedStrength.fitnessDays,
                                fatigueDays: learnedStrength.fatigueDays,
                                fitnessRange: fit.strengthFitnessDaysRange,
                                fatigueRange: fit.strengthFatigueDaysRange,
                                isLearned: true, observations: observations,
                                qualifyingWeeks: qualifyingWeeks)
        } else {
            recovery = Recovery(fitnessDays: FormParams.prior.fitnessDays,
                                fatigueDays: FormParams.prior.fatigueDays,
                                fitnessRange: StrengthRateFit.priorBand(FormParams.prior.fitnessDays),
                                fatigueRange: StrengthRateFit.priorBand(FormParams.prior.fatigueDays),
                                isLearned: false, observations: observations,
                                qualifyingWeeks: qualifyingWeeks)
        }

        let pooled = adherence.pooled
        self.pooled = pooled
        func row(label: String, rate: AdherenceModel.Rate) -> AdherenceRow {
            let status: AdherenceStatus
            if rate.samples < AdherenceModel.minSamples {
                status = .tooFew
            } else if pooled.rate - rate.rate >= AdherenceModel.weakMargin - 1e-9 {
                status = .faded
            } else {
                status = .kept
            }
            var reason = "\(rate.happened) of \(rate.samples) planned days happened in the last "
                + "\(SessionLikelihoodEngine.windowDays) days, against "
                + "\(pooled.happened) of \(pooled.samples) overall."
            if status == .tooFew { reason += " Too few days to tell yet." }
            return AdherenceRow(label: label, rate: rate, status: status, reason: reason)
        }
        weekdays = Weekday.allCases.compactMap { day in
            adherence.weekdays[day].map { row(label: day.short, rate: $0) }
        }
        let lengthLabels: [AdherenceModel.LengthBucket: String] = [
            .short: "Short (under \(AdherenceModel.shortBelowMinutes) min)",
            .medium: "Mid-length (\(AdherenceModel.shortBelowMinutes) to \(AdherenceModel.longAboveMinutes) min)",
            .long: "Long (over \(AdherenceModel.longAboveMinutes) min)",
        ]
        lengths = AdherenceModel.LengthBucket.allCases.compactMap { bucket in
            adherence.lengths[bucket].map { row(label: lengthLabels[bucket] ?? bucket.label, rate: $0) }
        }
        weakSlots = adherence.weakSlots()
    }
}
