// BeliefScreenModelTests.swift — user model 4.2: what the belief page shows.

import XCTest
@testable import PhaseTraining

final class BeliefScreenModelTests: XCTestCase {

    private typealias A = AdherenceModel
    private typealias E = SessionLikelihoodEngine
    private typealias M = BeliefScreenModel

    private let denver: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        c.firstWeekday = 2
        return c
    }()

    private func monday() -> Date { denver.date(from: DateComponents(year: 2026, month: 10, day: 5))! }
    private func day(_ offset: Int) -> Date { denver.date(byAdding: .day, value: offset, to: monday())! }
    private var now: Date { day(0).addingTimeInterval(5 * 3_600) }

    private func outcome(_ offset: Int, plannedMinutes: Int? = nil) -> DayOutcome {
        let d = day(offset)
        return DayOutcome(sessionId: Double.random(in: 0...1e9), date: d.addingTimeInterval(18 * 3_600),
                          kind: .asPlanned, plannedDayKind: .lift, plannedTitle: nil, plannedRoutineId: nil,
                          plannedExercises: [], plannedWorkingSets: 0, plannedMinutes: plannedMinutes,
                          targetMinutes: nil, loggedTemplateId: "", loggedTitle: "",
                          loggedExercises: [], completedWorkingSets: 0, durationMinutes: 0, swaps: [],
                          dropped: [], added: [], recordedAt: d.addingTimeInterval(20 * 3_600))
    }
    private func miss(_ offset: Int) -> MissedWorkoutEntry {
        let d = day(offset)
        return MissedWorkoutEntry(date: d, plannedKind: .lift, plannedTitle: nil, resolution: .dropped,
                                  loggedAt: d.addingTimeInterval(30 * 3_600))
    }
    private func adherence(_ outcomes: [DayOutcome] = [], _ missed: [MissedWorkoutEntry] = []) -> AdherenceModel {
        AdherenceModel(history: E.History(outcomes: outcomes, missed: missed, sessionStarts: []),
                       snapshots: [], sessions: [], defaultMinutes: 90, now: now, calendar: denver)
    }

    private func events(_ offsets: [Int], _ minutes: [Quality: Double]) -> [QualityLoadEvent] {
        offsets.map { QualityLoadEvent(date: day($0), minutes: minutes) }
    }

    private func model(events: [QualityLoadEvent] = [], fit: UserModelFit? = nil, observations: Int = 0,
                       weeks: Int = 0, adherence: AdherenceModel? = nil) -> BeliefScreenModel {
        BeliefScreenModel(loadEvents: events, fit: fit, observations: observations, qualifyingWeeks: weeks,
                          adherence: adherence ?? self.adherence(), now: now, calendar: denver)
    }

    private let learnedParams = FormParams(fitnessDays: 35, fatigueDays: 9, gain: 3)

    func test_coldStart() {
        let m = model()
        XCTAssertTrue(m.isColdStart)
        XCTAssertEqual(m.form.map(\.quality), Quality.allCases)
        XCTAssertTrue(m.form.allSatisfy { $0.value == nil && $0.source == .defaultPrior && $0.loadDays == 0 })
        XCTAssertEqual(m.form[0].word, "No logged load")
        XCTAssertEqual(m.recovery.fitnessDays, 42)
        XCTAssertEqual(m.recovery.fatigueDays, 7)
        XCTAssertEqual(m.recovery.fitnessRange, StrengthRateFit.priorBand(42))
        XCTAssertEqual(m.recovery.fatigueRange, StrengthRateFit.priorBand(7))
        XCTAssertFalse(m.recovery.isLearned)
        XCTAssertEqual(m.recovery.detail, "Default until 8 weeks with 2+ lift days and 6 main-lift top sets. So far: 0 weeks, 0 top sets.")
        XCTAssertTrue(m.weekdays.isEmpty)
        XCTAssertTrue(m.lengths.isEmpty)
        XCTAssertTrue(m.weakSlots.isEmpty)
    }

    func test_learnedFit_strengthLearned_othersDefault_storedRanges() {
        let fit = UserModelFit(fittedAt: now, strength: learnedParams, strengthIsLearned: true,
                               strengthFitnessDaysRange: 27...46, strengthFatigueDaysRange: 6...12)
        let ev = events([-1, -3, -5], [.strength: 60, .aerobic: 40])
        let m = model(events: ev, fit: fit, observations: 14, weeks: 9)
        XCTAssertFalse(m.isColdStart)
        XCTAssertEqual(m.form[0].source, .learned)
        XCTAssertEqual(m.form[1].source, .defaultPrior)
        XCTAssertEqual(m.form[2].source, .defaultPrior)
        XCTAssertNotNil(m.form[0].value)
        XCTAssertNotNil(m.form[1].value)
        XCTAssertNil(m.form[2].value)
        XCTAssertEqual(m.form[0].loadDays, 3)
        XCTAssertEqual(m.form[2].loadDays, 0)
        XCTAssertEqual(m.recovery.fitnessDays, 35)
        XCTAssertEqual(m.recovery.fatigueDays, 9)
        XCTAssertEqual(m.recovery.fitnessRange, 27...46)
        XCTAssertEqual(m.recovery.fatigueRange, 6...12)
        XCTAssertTrue(m.recovery.isLearned)
        XCTAssertEqual(m.recovery.detail, "Learned from 14 top sets over 9 weeks.")
    }

    func test_fitPresentButNotLearned_readsDefault() {
        let fit = UserModelFit(fittedAt: now, strength: learnedParams, strengthIsLearned: false)
        let m = model(events: events([-1], [.strength: 60]), fit: fit, observations: 3, weeks: 2)
        XCTAssertEqual(m.form[0].source, .defaultPrior)
        XCTAssertEqual(m.recovery.fitnessDays, 42)
        XCTAssertEqual(m.recovery.fatigueDays, 7)
        XCTAssertFalse(m.recovery.isLearned)
        XCTAssertTrue(m.recovery.detail.hasSuffix("So far: 2 weeks, 3 top sets."))
    }

    func test_learnedFit_withNilRanges_keepsNil() {
        let fit = UserModelFit(fittedAt: now, strength: learnedParams, strengthIsLearned: true)
        let m = model(fit: fit)
        XCTAssertTrue(m.recovery.isLearned)
        XCTAssertEqual(m.recovery.fitnessDays, 35)
        XCTAssertNil(m.recovery.fitnessRange)
        XCTAssertNil(m.recovery.fatigueRange)
    }

    func test_formWord_thresholds() {
        func word(_ v: Double?) -> String { M.FormRow(quality: .strength, value: v, source: .defaultPrior, loadDays: 0).word }
        XCTAssertEqual(word(0.44), "Tired")
        XCTAssertEqual(word(0.45), "Neutral")
        XCTAssertEqual(word(0.55), "Neutral")
        XCTAssertEqual(word(0.56), "Fresh")
        XCTAssertEqual(word(nil), "No logged load")
    }

    func test_adherence_fadedKeptTooFew_andLengthRows() throws {
        // 21 mid-length lifts on Mon, Tue, Wed; Thursdays missed 8 times (long by default);
        // Fridays missed twice.
        let kept = (1...7).flatMap { k in [0, 1, 2].map { outcome(-7 * k + $0, plannedMinutes: 60) } }
        let thu = (0..<8).map { miss(-4 - 7 * $0) }
        let fri = (0..<2).map { miss(-3 - 7 * $0) }
        let m = model(adherence: adherence(kept, thu + fri))

        XCTAssertEqual(m.pooled.happened, 21)
        XCTAssertEqual(m.pooled.missed, 10)
        XCTAssertEqual(m.weekdays.map(\.label), ["Mon", "Tue", "Wed", "Thu", "Fri"])
        let byLabel = Dictionary(uniqueKeysWithValues: m.weekdays.map { ($0.label, $0) })
        XCTAssertEqual(byLabel["Mon"]?.status, .kept)
        XCTAssertEqual(byLabel["Thu"]?.status, .faded)
        XCTAssertEqual(byLabel["Fri"]?.status, .tooFew)
        XCTAssertEqual(byLabel["Thu"]?.reason, "0 of 8 planned days happened in the last 90 days, against 21 of 31 overall.")
        XCTAssertEqual(byLabel["Fri"]?.reason, "0 of 2 planned days happened in the last 90 days, against 21 of 31 overall. Too few days to tell yet.")

        XCTAssertEqual(m.lengths.map(\.label), ["Mid-length (45 to 70 min)", "Long (over 70 min)"])
        XCTAssertEqual(m.lengths[0].status, .kept)
        XCTAssertEqual(m.lengths[1].status, .faded)
        XCTAssertEqual(m.weakSlots.count, 1)
        XCTAssertEqual(m.weakSlots[0].slot.weekday, .thursday)
        XCTAssertFalse(m.isColdStart)
    }

    // MARK: - Lift trends (4.3)

    private func pred(_ lift: StrengthStandards.CanonicalLift, daysAgo: Int, mid: Double = 200,
                      lastValue: Double, actual: Double? = 200) -> FrozenLiftPrediction {
        let frozen = now.addingTimeInterval(-Double(daysAgo) * 86_400)
        return FrozenLiftPrediction(lift: lift, frozenAt: frozen, mid: mid, low: mid - 10, high: mid + 10,
                                    lastValue: lastValue, slopePerDay: 0, actual: actual,
                                    scoredAt: actual == nil ? nil : frozen.addingTimeInterval(86_400))
    }
    private func trendModel(_ preds: [FrozenLiftPrediction], obs: [StrengthObservation] = [],
                            imperial: Bool = true) -> BeliefScreenModel {
        BeliefScreenModel(loadEvents: [], fit: nil, observations: 0, qualifyingWeeks: 0,
                          adherence: adherence(), now: now, calendar: denver,
                          strengthObservations: obs, predictions: preds, usesImperial: imperial)
    }
    private func ob(_ lift: StrengthStandards.CanonicalLift, daysAgo: Int, _ e1RM: Double) -> StrengthObservation {
        StrengthObservation(lift: lift, date: now.addingTimeInterval(-Double(daysAgo) * 86_400), e1RM: e1RM)
    }
    /// Trend error 0, last-value error 10: the gate passes at 30 pairs.
    private func passing(_ lift: StrengthStandards.CanonicalLift, n: Int = 30) -> [FrozenLiftPrediction] {
        (0..<n).map { pred(lift, daysAgo: 100 + $0, lastValue: 210) }
    }

    func test_liftTrends_noData_everyMainLiftGated() {
        let m = trendModel([])
        XCTAssertEqual(m.liftTrends.map(\.lift), [.bench, .squat, .deadlift, .ohp])
        for row in m.liftTrends {
            XCTAssertEqual(row.gateText, "0 of 30 checks so far")
            XCTAssertNil(row.caption)
            XCTAssertTrue(row.points.isEmpty && row.band.isEmpty)
        }
    }

    func test_liftTrends_fewPairs_gated() {
        let preds = (0..<5).map { pred(.squat, daysAgo: 10 + $0, lastValue: 210) }
        let obs = [ob(.squat, daysAgo: 3, 220)]
        let row = trendModel(preds, obs: obs).liftTrends[1]
        XCTAssertEqual(row.lift, .squat)
        XCTAssertEqual(row.gateText, "5 of 30 checks so far")
        XCTAssertTrue(row.points.isEmpty && row.band.isEmpty)
        XCTAssertNil(row.caption)
    }

    func test_liftTrends_thirtyPairsTrendNotBetter_gated() {
        let preds = (0..<30).map { pred(.squat, daysAgo: 10 + $0, mid: 210, lastValue: 205) }
        let row = trendModel(preds).liftTrends[1]
        XCTAssertFalse(row.scorecard.passes)
        let text = try? XCTUnwrap(row.gateText)
        XCTAssertTrue(text?.contains("30 checks") == true)
        XCTAssertTrue(text?.contains("has not beaten") == true)
        XCTAssertTrue(row.points.isEmpty && row.band.isEmpty)
        XCTAssertNil(row.caption)
    }

    func test_liftTrends_passing_windowedPointsAndBand() {
        let preds = passing(.bench) + [pred(.bench, daysAgo: 20, lastValue: 210),
                                       pred(.bench, daysAgo: 50, lastValue: 210)]
        let obs = [ob(.bench, daysAgo: 10, 230), ob(.bench, daysAgo: 60, 215), ob(.bench, daysAgo: 90, 150),
                   ob(.bench, daysAgo: -2, 300), ob(.squat, daysAgo: 5, 999)]
        let row = trendModel(preds, obs: obs).liftTrends[0]
        XCTAssertNil(row.gateText)
        XCTAssertEqual(row.caption, "Off by about 0 lb on average, against 10 lb for your last lift.")
        XCTAssertEqual(row.points.map(\.value), [215, 230])
        XCTAssertEqual(row.band.count, 2)
        XCTAssertTrue(row.band[0].date < row.band[1].date)
        XCTAssertEqual(row.band[0].low, 190)
        XCTAssertEqual(row.band[0].high, 210)
    }

    func test_liftTrends_kgConvertsPointsBandAndCaption() {
        let preds = passing(.bench) + [pred(.bench, daysAgo: 20, lastValue: 210)]
        let row = trendModel(preds, obs: [ob(.bench, daysAgo: 10, 220)], imperial: false).liftTrends[0]
        XCTAssertEqual(row.points.first?.value ?? 0, BodyMetrics.lbToKg(220), accuracy: 1e-9)
        XCTAssertEqual(row.band.first?.mid ?? 0, BodyMetrics.lbToKg(200), accuracy: 1e-9)
        XCTAssertEqual(row.band.first?.high ?? 0, BodyMetrics.lbToKg(210), accuracy: 1e-9)
        XCTAssertEqual(row.caption, "Off by about 0 kg on average, against 5 kg for your last lift.")
    }
}
