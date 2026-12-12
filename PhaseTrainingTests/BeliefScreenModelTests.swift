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
}
