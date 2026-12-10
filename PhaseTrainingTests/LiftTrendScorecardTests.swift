// LiftTrendScorecardTests.swift — frozen lift-trend predictions, scoring and
// the trend-versus-last-value scorecard (user model 1.6).

import XCTest
@testable import PhaseTraining

final class LiftTrendScorecardTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 1_759_104_000) // 2025-09-29, a Monday UTC
    private let day: TimeInterval = 86_400
    private let never: (Date) -> Bool = { _ in false }

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    private func at(_ dayIndex: Int, hour: Double = 17) -> Date {
        monday.addingTimeInterval(Double(dayIndex) * day + hour * 3600)
    }

    private func squat(_ date: Date, _ weight: Double, reps: Int = 5) -> LoadSet {
        LoadSet(date: date, exercise: "Barbell Back Squat", weight: weight, reps: reps)
    }

    /// One squat set on the Monday of weeks 0..<weeks, 5 lb heavier each week.
    private func risingSquat(weeks: Int = 8) -> [LoadSet] {
        (0..<weeks).map { squat(at(7 * $0), 200 + 5 * Double($0)) }
    }

    private func freeze(_ predictions: [FrozenLiftPrediction] = [], sets: [LoadSet], now: Date,
                        isExcluded: (Date) -> Bool = { _ in false }) -> [FrozenLiftPrediction] {
        LiftTrendPredictions.freeze(predictions, sets: sets, now: now, isExcluded: isExcluded, calendar: utc)
    }

    private func score(_ predictions: [FrozenLiftPrediction], sets: [LoadSet],
                       isExcluded: (Date) -> Bool = { _ in false }) -> [FrozenLiftPrediction] {
        LiftTrendPredictions.score(predictions, sets: sets, isExcluded: isExcluded, calendar: utc)
    }

    private func week(_ date: Date) -> Date {
        utc.dateInterval(of: .weekOfYear, for: date)!.start
    }

    // MARK: - 1. Freeze

    func test_freeze_risingSquat_freezesOneSquatPredictionOnly() throws {
        let now = at(56, hour: 8)
        let frozen = freeze(sets: risingSquat(), now: now)

        XCTAssertEqual(frozen.count, 1, "no history, no prediction for the other main lifts")
        let p = try XCTUnwrap(frozen.first)
        XCTAssertEqual(p.lift, .squat)
        XCTAssertEqual(p.frozenAt, now)
        XCTAssertNil(p.actual)
        XCTAssertNil(p.scoredAt)
        XCTAssertGreaterThan(try XCTUnwrap(p.slopePerDay), 0)
        XCTAssertLessThanOrEqual(p.low, p.mid)
        XCTAssertLessThanOrEqual(p.mid, p.high)
        XCTAssertGreaterThanOrEqual(p.low, 0)
        XCTAssertEqual(p.lastValue, StrengthStandards.epley1RM(weight: 235, reps: 5), accuracy: 1e-9)
        for lift in StrengthRateFit.mainLifts where lift != .squat {
            XCTAssertFalse(frozen.contains { $0.lift == lift })
        }
    }

    func test_freeze_skipsALiftUnderTheTrendMinimum() {
        let frozen = freeze(sets: risingSquat(weeks: LiftTrend.minPoints - 1), now: at(56, hour: 8))
        XCTAssertTrue(frozen.isEmpty)
    }

    // MARK: - 2. Idempotent within a week

    func test_freeze_twiceInOneWeek_addsNothingTheSecondTime() {
        let sets = risingSquat()
        let first = freeze(sets: sets, now: at(56, hour: 8))
        let second = freeze(first, sets: sets + [squat(at(57), 240)], now: at(60, hour: 8))
        XCTAssertEqual(second, first)
    }

    func test_freeze_aScoredPredictionThisWeekBlocksAnotherForThatLift() throws {
        let sets = risingSquat()
        var first = freeze(sets: sets, now: at(56, hour: 8))
        first[0].actual = 280
        first[0].scoredAt = at(56)
        let second = freeze(first, sets: sets, now: at(58, hour: 8))
        XCTAssertEqual(second, first)
    }

    // MARK: - 3. Rollover

    func test_freeze_laterWeek_dropsLastWeeksOpenPredictionAndKeepsScored() throws {
        let sets = risingSquat()
        let lastWeek = try XCTUnwrap(freeze(sets: sets, now: at(56, hour: 8)).first)
        let scored = FrozenLiftPrediction(lift: .squat, frozenAt: at(49, hour: 8), mid: 230, low: 220,
                                          high: 240, lastValue: 268, slopePerDay: 0.7,
                                          actual: 270, scoredAt: at(49))
        let now = at(63, hour: 8)
        let next = freeze([scored, lastWeek], sets: sets, now: now)

        XCTAssertFalse(next.contains { $0.id == lastWeek.id }, "an open prediction from an earlier week is dropped")
        XCTAssertTrue(next.contains(scored), "scored predictions are kept")
        let open = next.filter { $0.actual == nil }
        XCTAssertEqual(open.count, 1)
        XCTAssertEqual(open.first?.lift, .squat)
        XCTAssertEqual(open.first.map { week($0.frozenAt) }, week(now))
    }

    // MARK: - 4. Score

    func test_score_firstLaterDayTopSet_skipsExcludedDaysAndEarlierSets() throws {
        let frozenAt = at(56, hour: 8)
        let open = FrozenLiftPrediction(lift: .squat, frozenAt: frozenAt, mid: 275, low: 265,
                                        high: 285, lastValue: 274, slopePerDay: 0.5)
        let onlyEarlier = FrozenLiftPrediction(lift: .deadlift, frozenAt: frozenAt, mid: 300, low: 290,
                                               high: 310, lastValue: 300, slopePerDay: 0)
        let already = FrozenLiftPrediction(lift: .squat, frozenAt: at(49, hour: 8), mid: 270, low: 260,
                                           high: 280, lastValue: 268, slopePerDay: 0.4,
                                           actual: 271, scoredAt: at(49))
        let excludedDay = utc.startOfDay(for: at(57))
        let sets = [
            squat(at(55), 300),                       // before frozenAt
            squat(at(56, hour: 7), 300),              // same day, before frozenAt
            squat(at(57), 260),                       // excluded day
            squat(at(58, hour: 9), 230),
            squat(at(58, hour: 17), 240),             // top on the first scoring day: 280
            squat(at(58, hour: 18), 245, reps: 3),    // 269.5
            squat(at(59), 400),                       // a later day never counts
            LoadSet(date: at(55), exercise: "Deadlift", weight: 315, reps: 3),
        ]
        let scored = score([open, onlyEarlier, already], sets: sets,
                           isExcluded: { self.utc.isDate($0, inSameDayAs: excludedDay) })

        XCTAssertEqual(scored.count, 3)
        XCTAssertEqual(try XCTUnwrap(scored[0].actual), StrengthStandards.epley1RM(weight: 240, reps: 5),
                       accuracy: 1e-9)
        XCTAssertEqual(scored[0].scoredAt, at(58, hour: 17))
        XCTAssertEqual(scored[0].id, open.id)
        XCTAssertEqual(scored[0].mid, open.mid, "scoring leaves the frozen line alone")
        XCTAssertNil(scored[1].actual, "sets before frozenAt never score")
        XCTAssertNil(scored[1].scoredAt)
        XCTAssertEqual(scored[2], already, "a scored prediction is returned unchanged")
    }

    func test_score_ignoresZeroWeightAndOtherLifts() {
        let open = FrozenLiftPrediction(lift: .squat, frozenAt: at(56, hour: 8), mid: 275, low: 265,
                                        high: 285, lastValue: 274)
        let sets = [squat(at(57), 0),
                    LoadSet(date: at(57), exercise: "Goblet Squat", weight: 70, reps: 10),
                    LoadSet(date: at(57), exercise: "Bench Press", weight: 185, reps: 5)]
        XCTAssertEqual(score([open], sets: sets), [open])
    }

    // MARK: - 5. No peeking

    func test_freeze_setsAfterNowDoNotChangeThePrediction() throws {
        // Wednesday of week 7: that week's Monday set is the latest known.
        let now = at(51, hour: 8)
        let history = risingSquat()
        let later = [squat(at(51, hour: 17), 300),   // heavier, same week, after now
                     squat(at(63), 320)]             // next week
        let without = try XCTUnwrap(freeze(sets: history, now: now).first)
        let with = try XCTUnwrap(freeze(sets: history + later, now: now).first)

        XCTAssertEqual(with.mid, without.mid, accuracy: 1e-9)
        XCTAssertEqual(with.low, without.low, accuracy: 1e-9)
        XCTAssertEqual(with.high, without.high, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(with.slopePerDay), try XCTUnwrap(without.slopePerDay), accuracy: 1e-9)
        XCTAssertEqual(with.lastValue, without.lastValue)
        XCTAssertEqual(with.lastValue, StrengthStandards.epley1RM(weight: 235, reps: 5), accuracy: 1e-9)
    }

    // MARK: - 6. Scorecard

    private func pair(_ lift: StrengthStandards.CanonicalLift = .squat, i: Int, mid: Double,
                      lastValue: Double, actual: Double) -> FrozenLiftPrediction {
        FrozenLiftPrediction(lift: lift, frozenAt: at(7 * i, hour: 8), mid: mid, low: mid - 10,
                             high: mid + 10, lastValue: lastValue, slopePerDay: 0,
                             actual: actual, scoredAt: at(7 * i + 2))
    }

    func test_scorecard_thirtyPairsWithTheTrendCloser_passes() {
        let preds = (0..<LiftTrendScorecard.requiredPairs).map { pair(i: $0, mid: 100, lastValue: 90, actual: 101) }
        let card = LiftTrendScorecard.from(preds)
        XCTAssertEqual(card.pairs, 30)
        XCTAssertEqual(card.trendMAE, 1, accuracy: 1e-9)
        XCTAssertEqual(card.lastValueMAE, 11, accuracy: 1e-9)
        XCTAssertTrue(card.passes)
    }

    func test_scorecard_twentyNinePairs_doesNotPass() {
        let preds = (0..<29).map { pair(i: $0, mid: 100, lastValue: 90, actual: 101) }
        let open = FrozenLiftPrediction(lift: .squat, frozenAt: at(300), mid: 100, low: 90, high: 110,
                                        lastValue: 90)
        let card = LiftTrendScorecard.from(preds + [open])
        XCTAssertEqual(card.pairs, 29, "open predictions are not pairs")
        XCTAssertFalse(card.passes)
    }

    func test_scorecard_trendWorse_doesNotPass() {
        let preds = (0..<40).map { pair(i: $0, mid: 120, lastValue: 90, actual: 101) }
        let card = LiftTrendScorecard.from(preds)
        XCTAssertEqual(card.pairs, 40)
        XCTAssertGreaterThan(card.trendMAE, card.lastValueMAE)
        XCTAssertFalse(card.passes)
    }

    func test_scorecard_perLiftFilter_countsOnlyThatLift() {
        let squats = (0..<30).map { pair(.squat, i: $0, mid: 100, lastValue: 90, actual: 101) }
        let benches = (0..<5).map { pair(.bench, i: $0, mid: 80, lastValue: 70, actual: 100) }
        XCTAssertEqual(LiftTrendScorecard.from(squats + benches).pairs, 35)
        XCTAssertEqual(LiftTrendScorecard.from(squats + benches, lift: .squat).pairs, 30)
        XCTAssertTrue(LiftTrendScorecard.from(squats + benches, lift: .squat).passes)
        let bench = LiftTrendScorecard.from(squats + benches, lift: .bench)
        XCTAssertEqual(bench.pairs, 5)
        XCTAssertFalse(bench.passes)
        XCTAssertEqual(LiftTrendScorecard.from(squats + benches, lift: .deadlift),
                       LiftTrendScorecard(pairs: 0, trendMAE: 0, lastValueMAE: 0, passes: false))
    }

    func test_scorecard_zeroPairs() {
        XCTAssertEqual(LiftTrendScorecard.from([]),
                       LiftTrendScorecard(pairs: 0, trendMAE: 0, lastValueMAE: 0, passes: false))
    }

    func test_trendValue_readsTheFrozenLineAtTheScoredDate() throws {
        var p = FrozenLiftPrediction(lift: .squat, frozenAt: at(0, hour: 8), mid: 100, low: 90, high: 110,
                                     lastValue: 95, slopePerDay: 1)
        XCTAssertNil(p.trendValue, "nil until scored")
        p.actual = 104
        p.scoredAt = at(4, hour: 8)
        XCTAssertEqual(try XCTUnwrap(p.trendValue), 104, accuracy: 1e-9)
        let card = LiftTrendScorecard.from([p])
        XCTAssertEqual(card.trendMAE, 0, accuracy: 1e-9, "the slope is scored, not the freeze-date mid")
        XCTAssertEqual(card.lastValueMAE, 9, accuracy: 1e-9)

        p.slopePerDay = nil
        XCTAssertEqual(try XCTUnwrap(p.trendValue), 100, accuracy: 1e-9, "a pre-1.6 record reads slope 0")
    }

    // MARK: - 7. Codable

    func test_prePointSixPayload_withoutSlope_decodes() throws {
        let json = """
        [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","lift":"squat","frozenAt":1759219200,
          "mid":140,"low":132,"high":148,"lastValue":137.5,"actual":141,"scoredAt":1759564800}]
        """
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        let decoded = try d.decode([FrozenLiftPrediction].self, from: Data(json.utf8))
        let p = try XCTUnwrap(decoded.first)
        XCTAssertNil(p.slopePerDay)
        XCTAssertEqual(p.actual, 141)
        XCTAssertEqual(try XCTUnwrap(p.trendValue), 140, accuracy: 1e-9)
    }

    func test_slope_roundTripsThroughTheStore() throws {
        let suite = "LiftTrendScorecardTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserModelStore(defaults: defaults)
        let p = FrozenLiftPrediction(lift: .bench, frozenAt: at(0), mid: 200, low: 190, high: 210,
                                     lastValue: 198, slopePerDay: 0.25)
        store.predictions = [p]
        XCTAssertEqual(UserModelStore(defaults: defaults).predictions.first?.slopePerDay, 0.25)
    }

    // MARK: - 8. Wiring

    private func saved(_ start: Date, weight: String) -> SavedSession {
        let ex = LoggedExercise(id: "gex-a", name: "Barbell Back Squat", type: nil, unit: "lbs", targetSets: 3,
                                targetReps: 5, rest: 120,
                                sets: (1...3).map { LoggedSet(num: $0, weight: weight, reps: "5", rpe: "", done: true) },
                                prevSets: [])
        return SavedSession(templateId: "gen-x", name: "Lower", category: "Generated", startTime: start,
                            exercises: [ex], feel: nil, note: nil, endTime: start.addingTimeInterval(3600),
                            duration: 3600)
    }

    private func wiredStore(_ defaults: UserDefaults, sessions: SessionStore?) -> PlanStore {
        let plan = PlanStore(defaults: defaults, today: Date())
        plan.sessionStore = sessions
        plan.importedSetsProvider = { [] }
        return plan
    }

    func test_wiring_freezeWritesPredictions_andNilSessionStoreWritesNothing() throws {
        let suite = "LiftTrendScorecardTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        let history = (1...8).map { saved(now.addingTimeInterval(-Double(7 * $0) * day),
                                          weight: String(240 - 5 * $0)) }

        let unwired = wiredStore(defaults, sessions: nil)
        unwired.refreshLiftTrendPredictions(now: now, freeze: true)
        XCTAssertNil(defaults.data(forKey: UserModelStore.predictionsKey), "no sessionStore, no write")

        let sessions = SessionStore(defaults: defaults, userDB: UserDatabase(path: ":memory:"))
        sessions.savedSessions = history
        let plan = wiredStore(defaults, sessions: sessions)
        plan.refreshLiftTrendPredictions(now: now, freeze: true)
        XCTAssertNotNil(defaults.data(forKey: UserModelStore.predictionsKey))
        let frozen = UserModelStore(defaults: defaults).predictions
        XCTAssertEqual(frozen.map(\.lift), [.squat])
        XCTAssertNil(frozen.first?.actual)

        // A set logged after the freeze scores it through the save hook.
        let session = saved(now.addingTimeInterval(3600), weight: "245")
        sessions.savedSessions.insert(session, at: 0)
        plan.recordOutcome(for: session, abandoned: false, now: now.addingTimeInterval(7200))
        let scored = try XCTUnwrap(UserModelStore(defaults: defaults).predictions.first)
        XCTAssertEqual(try XCTUnwrap(scored.actual), StrengthStandards.epley1RM(weight: 245, reps: 5),
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(scored.scoredAt).timeIntervalSince1970,
                       session.startTime.timeIntervalSince1970, accuracy: 1e-3)
    }
}
