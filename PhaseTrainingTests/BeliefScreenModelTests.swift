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

    /// 4.7: the 1.4 steady-mesocycle fit (planted 25, fitted 35.75, range
    /// 27.7 to 46.1) leads with the range, point value second.
    func test_recoveryLines_leadWithWideRange() {
        let fitnessRange: ClosedRange<Double> = 27.7...46.1
        XCTAssertGreaterThan(fitnessRange.upperBound, 1.5 * fitnessRange.lowerBound)
        let fit = UserModelFit(fittedAt: now, strength: FormParams(fitnessDays: 35.75, fatigueDays: 9, gain: 3),
                               strengthIsLearned: true,
                               strengthFitnessDaysRange: fitnessRange, strengthFatigueDaysRange: 6...12)
        let m = model(fit: fit, observations: 14, weeks: 9)
        XCTAssertEqual(m.recovery.fitnessLine, "Fitness lasts 28 to 46 days, best guess 36")
        XCTAssertEqual(m.recovery.fatigueLine, "Fatigue lasts 6 to 12 days, best guess 9")
    }

    func test_recoveryLines_withoutRange_showPointOnly() {
        let fit = UserModelFit(fittedAt: now, strength: learnedParams, strengthIsLearned: true)
        let m = model(fit: fit)
        XCTAssertEqual(m.recovery.fitnessLine, "Fitness lasts 35 days")
        XCTAssertEqual(m.recovery.fatigueLine, "Fatigue lasts 9 days")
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

    // MARK: - Scorecard (4.5)

    private func scoreModel(results: [TestResult] = [], preds: [FrozenLiftPrediction] = [],
                            imperial: Bool = true) -> BeliefScreenModel {
        BeliefScreenModel(loadEvents: [], fit: nil, observations: 0, qualifyingWeeks: 0,
                          adherence: adherence(), now: now, calendar: denver,
                          predictions: preds, testResults: results, usesImperial: imperial)
    }
    private func result(_ lift: StrengthStandards.CanonicalLift, daysAgo: Double, weight: Double = 200,
                        reps: Int = 5, e1RM: Double, predicted: Double?) -> TestResult {
        TestResult(lift: lift, date: now.addingTimeInterval(-daysAgo * 86_400), weight: weight, reps: reps,
                   e1RM: e1RM, predicted: predicted)
    }
    private func scored(daysAgo: Double, trend: Double, last: Double, actual: Double) -> FrozenLiftPrediction {
        let at = now.addingTimeInterval(-daysAgo * 86_400)
        return FrozenLiftPrediction(lift: .bench, frozenAt: at.addingTimeInterval(-86_400), mid: trend, low: trend - 5,
                                    high: trend + 5, lastValue: last, slopePerDay: 0, actual: actual, scoredAt: at)
    }

    func test_scorecard_noData_emptyWeeksAndNoChecksSummary() {
        let m = scoreModel()
        XCTAssertTrue(m.scorecardWeeks.isEmpty)
        XCTAssertTrue(m.runningMAE.isEmpty)
        XCTAssertEqual(m.scorecardSummary, "No checks scored yet. Each week the trend is frozen and checked against your next lift.")
    }

    func test_scorecard_groupsTestsByWeek_newestFirst_liftOrder() {
        // now is Monday 05:00, so these fall in the two weeks before it.
        let squat = result(.squat, daysAgo: 3, e1RM: 300, predicted: 290)      // Fri prior week, later date
        let bench = result(.bench, daysAgo: 5, e1RM: 250, predicted: 260)      // Wed prior week
        let older = result(.deadlift, daysAgo: 10, weight: 315, reps: 3, e1RM: 350, predicted: nil)
        let future = result(.ohp, daysAgo: -1, e1RM: 100, predicted: 100)
        let m = scoreModel(results: [older, squat, bench, future])
        XCTAssertEqual(m.scorecardWeeks.count, 2)
        XCTAssertTrue(m.scorecardWeeks[0].weekStart > m.scorecardWeeks[1].weekStart)
        XCTAssertEqual(m.scorecardWeeks[0].tests.map(\.lift), [.bench, .squat])
        XCTAssertEqual(m.scorecardWeeks[0].tests[0].text, "Tested 200 lb x 5 for 250 lb. The trend said 260 lb. 10 lb under.")
        XCTAssertEqual(m.scorecardWeeks[0].tests[1].text, "Tested 200 lb x 5 for 300 lb. The trend said 290 lb. 10 lb over.")
        XCTAssertEqual(m.scorecardWeeks[1].tests.map(\.lift), [.deadlift])
        XCTAssertEqual(m.scorecardWeeks[1].tests[0].text, "Tested 315 lb x 3 for 350 lb. No trend was frozen before this test.")
        XCTAssertNil(m.scorecardWeeks[1].tests[0].predicted)
    }

    func test_scorecard_rightOn() {
        let m = scoreModel(results: [result(.bench, daysAgo: 5, e1RM: 250.2, predicted: 249.8)])
        XCTAssertEqual(m.scorecardWeeks[0].tests[0].text, "Tested 200 lb x 5 for 250 lb. The trend said 250 lb. Right on.")
    }

    func test_scorecard_runningMAE_cumulative_skipsUnscored() {
        let preds = [scored(daysAgo: 5, trend: 210, last: 220, actual: 200),   // trend 10, last 20
                     scored(daysAgo: 20, trend: 200, last: 190, actual: 200),   // trend 0, last 10
                     scored(daysAgo: 12, trend: 205, last: 215, actual: 200),   // trend 5, last 15
                     pred(.bench, daysAgo: 3, lastValue: 200, actual: nil)]
        let m = scoreModel(preds: preds)
        XCTAssertEqual(m.runningMAE.count, 3)
        XCTAssertTrue(m.runningMAE[0].date < m.runningMAE[1].date && m.runningMAE[1].date < m.runningMAE[2].date)
        XCTAssertEqual(m.runningMAE.map(\.pairs), [1, 2, 3])
        XCTAssertEqual(m.runningMAE.map(\.trendMAE), [0, 2.5, 5])
        XCTAssertEqual(m.runningMAE.map(\.lastValueMAE), [10, 12.5, 15])
        XCTAssertEqual(m.scorecardSummary, "Over 3 checks the trend has been off by about 5 lb, your last lift by about 15 lb.")
    }

    func test_scorecard_kgConvertsRowsAndMAE() {
        let preds = [scored(daysAgo: 5, trend: 210, last: 220, actual: 200),
                     scored(daysAgo: 4, trend: 210, last: 220, actual: 200)]
        let m = scoreModel(results: [result(.bench, daysAgo: 5, weight: 220, e1RM: 250, predicted: 240)],
                           preds: preds, imperial: false)
        XCTAssertEqual(m.runningMAE.last?.trendMAE ?? 0, BodyMetrics.lbToKg(10), accuracy: 1e-9)
        XCTAssertEqual(m.runningMAE.last?.lastValueMAE ?? 0, BodyMetrics.lbToKg(20), accuracy: 1e-9)
        let k = { (v: Double) in Int(BodyMetrics.lbToKg(v).rounded()) }
        XCTAssertEqual(m.scorecardWeeks[0].tests[0].text,
                       "Tested \(k(220)) kg x 5 for \(k(250)) kg. The trend said \(k(240)) kg. \(k(250) - k(240)) kg over.")
        XCTAssertTrue(m.scorecardSummary.hasSuffix("kg."))
    }
}
