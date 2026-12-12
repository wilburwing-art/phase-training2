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

        /// The range leads and the point value follows (4.7): a steady block
        /// cannot separate nearby constants, so the point leans on the prior.
        var fitnessLine: String { Self.line("Fitness", fitnessDays, fitnessRange) }
        var fatigueLine: String { Self.line("Fatigue", fatigueDays, fatigueRange) }

        static func line(_ name: String, _ value: Double, _ range: ClosedRange<Double>?) -> String {
            let point = Int(value.rounded())
            guard let range else { return "\(name) lasts \(point) days" }
            return "\(name) lasts \(Int(range.lowerBound.rounded())) to "
                + "\(Int(range.upperBound.rounded())) days, best guess \(point)"
        }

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

    struct LiftTrendRow: Equatable {
        struct ChartPoint: Equatable, Identifiable {
            let date: Date
            let value: Double
            var id: Date { date }
        }
        struct BandPoint: Equatable, Identifiable {
            let date: Date
            let low: Double
            let mid: Double
            let high: Double
            var id: Date { date }
        }

        let lift: StrengthStandards.CanonicalLift
        let scorecard: LiftTrendScorecard
        /// "lb" or "kg".
        let unit: String
        /// Empty unless the gate passed. Display unit.
        let points: [ChartPoint]
        /// Empty unless the gate passed. Display unit.
        let band: [BandPoint]
        /// Nil when the gate passed.
        let gateText: String?
        /// Nil when the gate has not passed.
        let caption: String?
    }

    struct ScorecardTest: Equatable, Identifiable {
        let id: UUID
        let lift: StrengthStandards.CanonicalLift
        let date: Date
        /// Display unit, the tested e1RM.
        let actual: Double
        /// Display unit. Nil when no trend was frozen before the test.
        let predicted: Double?
        let text: String
    }

    struct ScorecardWeek: Equatable, Identifiable {
        let weekStart: Date
        let tests: [ScorecardTest]
        var id: Date { weekStart }
    }

    struct RunningMAEPoint: Equatable, Identifiable {
        /// `scoredAt` of the pair that ends this point.
        let date: Date
        /// Cumulative count.
        let pairs: Int
        /// Display unit, cumulative mean.
        let trendMAE: Double
        let lastValueMAE: Double
        /// Unique per point; two lifts scored from one session share `date`.
        var id: Int { pairs }
    }

    let form: [FormRow]
    let recovery: Recovery
    let pooled: AdherenceModel.Rate
    let weekdays: [AdherenceRow]
    let lengths: [AdherenceRow]
    let weakSlots: [AdherenceModel.WeakSlot]
    let liftTrends: [LiftTrendRow]
    /// The user's corrections (4.4), newest start first.
    let corrections: [ModelCorrection]
    /// Test weeks, newest first (4.5).
    let scorecardWeeks: [ScorecardWeek]
    /// Cumulative MAE over every scored check, oldest first (4.5).
    let runningMAE: [RunningMAEPoint]
    let scorecardSummary: String

    var isColdStart: Bool { form.allSatisfy { $0.value == nil } && pooled.samples == 0 }

    init(loadEvents: [QualityLoadEvent], fit: UserModelFit?, observations: Int,
         qualifyingWeeks: Int, adherence: AdherenceModel, now: Date, calendar: Calendar = .current,
         strengthObservations: [StrengthObservation] = [], predictions: [FrozenLiftPrediction] = [],
         corrections: [ModelCorrection] = [], testResults: [TestResult] = [], usesImperial: Bool = true) {
        self.corrections = corrections.sorted { $0.start > $1.start }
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

        let windowStart = now.addingTimeInterval(-LiftTrend.windowDays * 86_400)
        let unit = usesImperial ? "lb" : "kg"
        func shown(_ lb: Double) -> Double { usesImperial ? lb : BodyMetrics.lbToKg(lb) }
        liftTrends = StrengthRateFit.mainLifts.map { lift in
            let card = LiftTrendScorecard.from(predictions, lift: lift)
            guard card.passes else {
                let text = card.pairs < LiftTrendScorecard.requiredPairs
                    ? "\(card.pairs) of \(LiftTrendScorecard.requiredPairs) checks so far"
                    : "\(card.pairs) checks so far. The trend has not beaten your last lift yet."
                return LiftTrendRow(lift: lift, scorecard: card, unit: unit, points: [], band: [],
                                    gateText: text, caption: nil)
            }
            let points = strengthObservations
                .filter { $0.lift == lift && $0.date > windowStart && $0.date <= now }
                .sorted { $0.date < $1.date }
                .map { LiftTrendRow.ChartPoint(date: $0.date, value: shown($0.e1RM)) }
            let band = predictions
                .filter { $0.lift == lift && $0.frozenAt > windowStart && $0.frozenAt <= now }
                .sorted { $0.frozenAt < $1.frozenAt }
                .map { LiftTrendRow.BandPoint(date: $0.frozenAt, low: shown($0.low), mid: shown($0.mid),
                                              high: shown($0.high)) }
            let caption = "Off by about \(Int(shown(card.trendMAE).rounded())) \(unit) on average, "
                + "against \(Int(shown(card.lastValueMAE).rounded())) \(unit) for your last lift."
            return LiftTrendRow(lift: lift, scorecard: card, unit: unit, points: points, band: band,
                                gateText: nil, caption: caption)
        }

        scorecardWeeks = Self.scorecardWeeks(testResults, now: now, calendar: calendar, unit: unit, shown: shown)
        runningMAE = Self.runningMAE(predictions, now: now, shown: shown)
        if let last = runningMAE.last {
            scorecardSummary = "Over \(last.pairs) checks the trend has been off by about "
                + "\(Int(last.trendMAE.rounded())) \(unit), your last lift by about "
                + "\(Int(last.lastValueMAE.rounded())) \(unit)."
        } else {
            scorecardSummary = "No checks scored yet. Each week the trend is frozen and checked against your next lift."
        }
    }

    private static func scorecardWeeks(_ results: [TestResult], now: Date, calendar: Calendar, unit: String,
                                       shown: (Double) -> Double) -> [ScorecardWeek] {
        func whole(_ v: Double) -> Int { Int(v.rounded()) }
        func test(_ r: TestResult) -> ScorecardTest {
            let actual = shown(r.e1RM)
            let set = "\(whole(shown(r.weight))) \(unit) x \(r.reps)"
            var text = "Tested \(set) for \(whole(actual)) \(unit)."
            var predicted: Double?
            if let p = r.predicted {
                let shownPredicted = shown(p)
                predicted = shownPredicted
                text += " The trend said \(whole(shownPredicted)) \(unit)."
                let diff = whole(actual) - whole(shownPredicted)
                if diff > 0 {
                    text += " \(diff) \(unit) over."
                } else if diff < 0 {
                    text += " \(-diff) \(unit) under."
                } else {
                    text += " Right on."
                }
            } else {
                text += " No trend was frozen before this test."
            }
            return ScorecardTest(id: r.id, lift: r.lift, date: r.date, actual: actual,
                                 predicted: predicted, text: text)
        }
        func liftIndex(_ lift: StrengthStandards.CanonicalLift) -> Int {
            StrengthRateFit.mainLifts.firstIndex(of: lift) ?? StrengthRateFit.mainLifts.count
        }
        let grouped = Dictionary(grouping: results.filter { $0.date <= now }) {
            calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? calendar.startOfDay(for: $0.date)
        }
        return grouped.keys.sorted(by: >).map { start in
            let ordered = (grouped[start] ?? []).sorted {
                let a = liftIndex($0.lift), b = liftIndex($1.lift)
                return a != b ? a < b : $0.date < $1.date
            }
            return ScorecardWeek(weekStart: start, tests: ordered.map(test))
        }
    }

    private static func runningMAE(_ predictions: [FrozenLiftPrediction], now: Date,
                                   shown: (Double) -> Double) -> [RunningMAEPoint] {
        let scored = predictions
            .filter { $0.actual != nil && $0.trendValue != nil && ($0.scoredAt ?? .distantFuture) <= now }
            .sorted {
                let a = $0.scoredAt ?? .distantFuture, b = $1.scoredAt ?? .distantFuture
                return a != b ? a < b : $0.frozenAt < $1.frozenAt
            }
        var trendError = 0.0, lastError = 0.0
        var points: [RunningMAEPoint] = []
        for (i, p) in scored.enumerated() {
            guard let actual = p.actual, let trend = p.trendValue, let at = p.scoredAt else { continue }
            trendError += abs(shown(trend) - shown(actual))
            lastError += abs(shown(p.lastValue) - shown(actual))
            let n = Double(i + 1)
            points.append(RunningMAEPoint(date: at, pairs: i + 1, trendMAE: trendError / n,
                                          lastValueMAE: lastError / n))
        }
        return points
    }
}
