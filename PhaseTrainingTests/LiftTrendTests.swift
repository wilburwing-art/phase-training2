// LiftTrendTests.swift — per-lift e1RM trend and band (user model 1.5).

import XCTest
@testable import PhaseTraining

final class LiftTrendTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 1_759_104_000) // 2025-09-29, a Monday UTC
    private let day: TimeInterval = 86_400

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    private func at(_ dayIndex: Int, hour: Double = 17) -> Date {
        monday.addingTimeInterval(Double(dayIndex) * day + hour * 3600)
    }

    /// Weekly squat top sets on weeks 1...count (day 7 * week), value from `e1RM(week)`.
    private func weekly(_ count: Int, lift: StrengthStandards.CanonicalLift = .squat,
                        _ e1RM: (Int) -> Double) -> [StrengthObservation] {
        (1...count).map { StrengthObservation(lift: lift, date: at(7 * $0), e1RM: e1RM($0)) }
    }

    private func width(_ band: LiftTrendBand) -> Double { band.high - band.low }

    private func assertBandInvariants(_ band: LiftTrendBand, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(band.low, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(band.low, band.mid, file: file, line: line)
        XCTAssertLessThanOrEqual(band.mid, band.high, file: file, line: line)
    }

    // MARK: - 1. Flat

    func test_flatHistory_midHoldsAndBandMeetsTheNoiseFloor() throws {
        let trend = LiftTrend(observations: weekly(12) { _ in 100 })
        let band = try XCTUnwrap(trend.predict(lift: .squat, at: at(7 * 13)))
        assertBandInvariants(band)
        // Week 1 sits exactly 84 days before the prediction date, on the
        // window's open end, so 11 of the 12 points count.
        XCTAssertEqual(band.points, 11)
        XCTAssertEqual(band.mid, 100, accuracy: 0.5)
        XCTAssertTrue(band.low <= 100 && 100 <= band.high)
        let halfWidth = (band.high - band.low) / 2
        XCTAssertGreaterThanOrEqual(halfWidth, LiftTrend.noiseFloorFraction * 100)
        XCTAssertLessThan(halfWidth, 5)
    }

    // MARK: - 2. Rising

    func test_risingHistory_predictsTheNextWeek() throws {
        let trend = LiftTrend(observations: weekly(12) { 100 + Double($0) })
        let band = try XCTUnwrap(trend.predict(lift: .squat, at: at(7 * 13)))
        assertBandInvariants(band)
        let truth = 113.0
        XCTAssertEqual(band.mid, truth, accuracy: 1)
        XCTAssertTrue(band.low <= truth && truth <= band.high)
    }

    // MARK: - 3. Noisy

    func test_noisyHistory_widensTheBandAndStillContainsTheLine() throws {
        let clean = try XCTUnwrap(LiftTrend(observations: weekly(12) { 100 + Double($0) })
            .predict(lift: .squat, at: at(7 * 13)))
        let noisy = try XCTUnwrap(LiftTrend(observations: weekly(12) { 100 + Double($0) + ($0 % 2 == 0 ? 4 : -4) })
            .predict(lift: .squat, at: at(7 * 13)))
        assertBandInvariants(noisy)
        XCTAssertGreaterThan(width(noisy), width(clean))
        let truth = 113.0
        XCTAssertTrue(noisy.low <= truth && truth <= noisy.high, "\(noisy)")
    }

    // MARK: - 4. Sparse

    func test_sparse_nilUnderFourPointsInTheWindow() throws {
        let predictAt = at(7 * 5)
        XCTAssertNil(LiftTrend(observations: weekly(3) { 100 + Double($0) }).predict(lift: .squat, at: predictAt))
        let four = try XCTUnwrap(LiftTrend(observations: weekly(4) { 100 + Double($0) })
            .predict(lift: .squat, at: predictAt))
        XCTAssertEqual(four.points, LiftTrend.minPoints)
        assertBandInvariants(four)

        // Three recent points plus two older than the window: still three in it.
        let predictLate = at(7 * 30)
        let recent = (27...29).map { StrengthObservation(lift: .squat, date: at(7 * $0), e1RM: 120) }
        let windowDays = Int(LiftTrend.windowDays)
        let old = [StrengthObservation(lift: .squat, date: at(7 * 30 - windowDays), e1RM: 110),
                   StrengthObservation(lift: .squat, date: at(7 * 30 - windowDays - 7), e1RM: 108)]
        XCTAssertNil(LiftTrend(observations: recent + old).predict(lift: .squat, at: predictLate))
    }

    func test_pointsAllOnOneDay_nil() {
        let sameDay = (0..<5).map { StrengthObservation(lift: .squat, date: at(7, hour: 8 + Double($0)), e1RM: 100) }
        XCTAssertNil(LiftTrend(observations: sameDay).predict(lift: .squat, at: at(14)))
    }

    // MARK: - 5. Layoff

    func test_layoff_widensTheBandAndAFullGapReturnsNil() throws {
        let trend = LiftTrend(observations: weekly(12) { 100 + Double($0) })
        let oneWeek = try XCTUnwrap(trend.predict(lift: .squat, at: at(7 * 13)))
        let sixWeeks = try XCTUnwrap(trend.predict(lift: .squat, at: at(7 * 18)))
        assertBandInvariants(sixWeeks)
        XCTAssertGreaterThan(width(sixWeeks), width(oneWeek))
        // Last point at week 12; a date more than 12 weeks later sees nothing.
        XCTAssertNil(trend.predict(lift: .squat, at: at(7 * 12 + Int(LiftTrend.windowDays) + 1)))
    }

    // MARK: - 6. No peeking

    func test_observationAfterThePredictionDate_changesNothing() throws {
        let history = weekly(12) { 100 + Double($0) }
        let predictAt = at(7 * 13)
        let before = try XCTUnwrap(LiftTrend(observations: history).predict(lift: .squat, at: predictAt))
        let future = StrengthObservation(lift: .squat, date: predictAt.addingTimeInterval(day), e1RM: 200)
        let after = try XCTUnwrap(LiftTrend(observations: history + [future]).predict(lift: .squat, at: predictAt))
        XCTAssertEqual(before, after)
    }

    // MARK: - 7. Per lift

    func test_squatHistory_givesNoBenchPrediction() {
        let trend = LiftTrend(observations: weekly(12) { 100 + Double($0) })
        XCTAssertNotNil(trend.predict(lift: .squat, at: at(7 * 13)))
        for lift in StrengthStandards.CanonicalLift.allCases where lift != .squat {
            XCTAssertNil(trend.predict(lift: lift, at: at(7 * 13)), "\(lift)")
        }
    }

    // MARK: - 8. Sets path

    func test_setsPath_matchesEquivalentObservations() throws {
        var sets: [LoadSet] = []
        var observations: [StrengthObservation] = []
        for week in 1...12 {
            let top = 200 + 2.5 * Double(week)
            let date = at(7 * week)
            sets.append(LoadSet(date: date, exercise: "Back Squat", weight: top * 0.7, reps: 8))
            sets.append(LoadSet(date: date, exercise: "Back Squat", weight: top, reps: 5))
            sets.append(LoadSet(date: date, exercise: "Bench Press", weight: 0, reps: 5))
            observations.append(StrengthObservation(lift: .squat, date: date,
                                                    e1RM: StrengthStandards.epley1RM(weight: top, reps: 5)))
        }
        let predictAt = at(7 * 13)
        let fromSets = try XCTUnwrap(LiftTrend(sets: sets, calendar: utc).predict(lift: .squat, at: predictAt))
        let fromObservations = try XCTUnwrap(LiftTrend(observations: observations).predict(lift: .squat, at: predictAt))
        XCTAssertEqual(fromSets.points, fromObservations.points)
        XCTAssertEqual(fromSets.mid, fromObservations.mid, accuracy: 1e-9)
        XCTAssertEqual(fromSets.low, fromObservations.low, accuracy: 1e-9)
        XCTAssertEqual(fromSets.high, fromObservations.high, accuracy: 1e-9)
        XCTAssertNil(LiftTrend(sets: sets, calendar: utc).predict(lift: .bench, at: predictAt))

        // Exclusion reaches the trend through weeklyTopSets.
        let excluded = LiftTrend(sets: sets, isExcluded: { $0 < self.at(7 * 10) }, calendar: utc)
        XCTAssertNil(excluded.predict(lift: .squat, at: predictAt))
    }

    func test_setsPath_heavierSetLaterInThePredictionWeek_changesNothing() throws {
        var sets: [LoadSet] = []
        for week in 1...12 {
            sets.append(LoadSet(date: at(7 * week), exercise: "Back Squat",
                                weight: 200 + 2.5 * Double(week), reps: 5))
        }
        // Monday of week 12 is the prediction date; Thursday of the same week
        // carries a heavier set the prediction must not see.
        let predictAt = at(7 * 12)
        let later = LoadSet(date: at(7 * 12 + 3), exercise: "Back Squat", weight: 300, reps: 5)
        let before = LiftTrend(sets: sets, calendar: utc)
        let after = LiftTrend(sets: sets + [later], calendar: utc)
        XCTAssertEqual(try XCTUnwrap(before.predict(lift: .squat, at: predictAt)),
                       try XCTUnwrap(after.predict(lift: .squat, at: predictAt)))
        XCTAssertEqual(before.latest(lift: .squat, at: predictAt), after.latest(lift: .squat, at: predictAt))
        XCTAssertEqual(after.latest(lift: .squat, at: predictAt)?.e1RM,
                       StrengthStandards.epley1RM(weight: 230, reps: 5))
    }

    // MARK: - t table

    func test_tQuantile_usesTheLargestTabulatedDfNotAbove() {
        XCTAssertEqual(LiftTrend.tQuantile(df: 1), 3.078)
        XCTAssertEqual(LiftTrend.tQuantile(df: 11), 1.372)
        XCTAssertEqual(LiftTrend.tQuantile(df: 30), 1.310)
        XCTAssertEqual(LiftTrend.tQuantile(df: 31), 1.282)
    }
}
