// FleetAdherenceRecoveryTests.swift — does `AdherenceModel` recover the
// weekday attendance the simulator planted? (backlog 2026-12 user model 1.12)
//
// Fixtures: fleet-v2-52w-s1-a-000{1..5}.json are eval-rig fleet-v2 output,
// `fleet simulate --generator v2 -n 5 -w 52 -s 1 --readiness ff-sleep-stress
// --mix population=1,near-overrun=1,near-drop=1,control-overrun=1,control-drop=1`
// (parameters_sha256 82f5c07f…), one athlete per archetype.
//
// What is planted. `truth.attendance_by_weekday` is the day-0 rate. The
// simulator (population.ts `weekdayRate`) adds `attendance.trend_per_26w`
// x day / 182 and clamps to 0.02...0.99, then replaces or lowers it on trip,
// illness, injury and sport-block days. So each weekday's planted rate is
// the mean of base + trend over its clean planned days (no `travel`, outside
// every `life_events` window) in the model's 90-day window, and the model is
// built from those clean days only.
//
// Tolerance per weekday: the larger of 0.10 and 2 binomial standard errors at
// the planted rate and that weekday's clean count. Weekdays with fewer than
// 10 clean planned days are printed and not scored.
//
// Bursty athletes are printed and not scored: the simulator draws their days
// from a burst on/off chain, and their truth file holds a flat `base` that
// is not the rate any day was drawn at (backlog 1.15).

import XCTest
@testable import PhaseTraining

final class FleetAdherenceRecoveryTests: XCTestCase {

    private static let ids = ["a-0001", "a-0002", "a-0003", "a-0004", "a-0005"]
    private static let minCleanDays = 10
    private static let toleranceFloor = 0.10
    private static let weekdayKeys: [Weekday: String] = [
        .monday: "mon", .tuesday: "tue", .wednesday: "wed", .thursday: "thu",
        .friday: "fri", .saturday: "sat", .sunday: "sun",
    ]
    /// Misses with a filed cause. Strict: the test fails once one passes, so
    /// the entry comes out with the fix.
    private static let knownMisses: [String: String] = [
        "a-0001 mon": "1.14: the weekday rate is shrunk toward the pooled rate by 12 pseudo-days, "
            + "so a planted 0.32 weak day with 12 samples reads about 0.6",
    ]

    private func athlete(_ id: String) throws -> FleetAthlete {
        let name = "fleet-v2-52w-s1-\(id)"
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"),
                                "\(name).json missing from the test bundle")
        return try FleetContract.decodeAthlete(try Data(contentsOf: url), source: url.lastPathComponent)
    }

    func testFixturesAreTheFiveArchetypesOverFiftyTwoWeeks() throws {
        let athletes = try Self.ids.map(athlete)
        XCTAssertEqual(athletes.map(\.persona),
                       ["population", "near-overrun", "near-drop", "control-overrun", "control-drop"])
        for a in athletes {
            XCTAssertEqual(a.schemaVersion, 2)
            XCTAssertEqual(a.days.count, 52 * 7, a.athleteId)
            XCTAssertNotNil(a.truth.lifeEvents, "\(a.athleteId): v2 truth carries life_events")
            XCTAssertNotNil(a.truth.params?["attendance.trend_per_26w"], "\(a.athleteId): trend missing")
        }
    }

    func testWeekdayRatesRecoverThePlantedBase() throws {
        let calendar = FleetContract.calendar
        var scored = 0
        for id in Self.ids {
            let a = try athlete(id)
            let h = try FleetConverter.convert(a, calendar: calendar)
            let trend = try XCTUnwrap(a.truth.params?["attendance.trend_per_26w"])
            let events = try (a.truth.lifeEvents ?? []).map {
                (start: try FleetContract.day($0.start), end: try FleetContract.day($0.end))
            }
            var clean = Set<Date>()
            for (date, day) in zip(h.dates, h.days) where !day.travel
                && !events.contains(where: { date >= $0.start && date <= $0.end }) {
                clean.insert(date)
            }
            let model = try XCTUnwrap(FleetReplay.userModel(h, calendar: calendar, keepDay: clean.contains))
            let first = try XCTUnwrap(h.dates.first)
            let windowStart = try XCTUnwrap(calendar.date(byAdding: .day,
                                                          value: -SessionLikelihoodEngine.windowDays,
                                                          to: model.now))

            if a.truth.habits.contains("bursty-attendance") {
                print("[1.12] \(id) \(a.persona): bursty, weekday rates not scored (1.15)")
                continue
            }
            print("[1.12] \(id) \(a.persona): trend \(fmt(trend))/26w, pooled \(fmt(model.adherence.pooled.rate))")
            for weekday in Weekday.allCases {
                let key = Self.weekdayKeys[weekday]!
                let base = try XCTUnwrap(a.truth.attendanceByWeekday[key])
                let days = h.dates.filter { d in
                    guard d >= windowStart, d < model.now, clean.contains(d),
                          let kind = h.plannedByDate[d]?.kind, kind == .lift || kind == .sport
                    else { return false }
                    return Weekday.from(date: d, calendar: calendar) == weekday
                }
                guard days.count >= Self.minCleanDays else {
                    print("[1.12]   \(key): \(days.count) clean planned days, not scored")
                    continue
                }
                let planted = days.map { d -> Double in
                    let index = Double(calendar.dateComponents([.day], from: first, to: d).day ?? 0)
                    return min(0.99, max(0.02, base + trend * index / 182))
                }.reduce(0, +) / Double(days.count)
                let tolerance = max(Self.toleranceFloor,
                                    2 * (planted * (1 - planted) / Double(days.count)).squareRoot())
                let rate = try XCTUnwrap(model.adherence.weekdays[weekday], "\(id) \(key): no rate")
                let miss = abs(rate.rate - planted)
                print("[1.12]   \(key): planted \(fmt(planted)) measured \(fmt(rate.rate))"
                      + " (raw \(rate.happened)/\(rate.samples)) tolerance \(fmt(tolerance)) miss \(fmt(miss))")
                scored += 1
                let label = "\(id) \(key)"
                let message = "\(label): planted \(fmt(planted)), measured \(fmt(rate.rate))"
                let check = { XCTAssertLessThanOrEqual(miss, tolerance, message) }
                if let reason = Self.knownMisses[label] {
                    XCTExpectFailure(reason, strict: true) { check() }
                } else {
                    check()
                }
            }
        }
        XCTAssertGreaterThanOrEqual(scored, 12, "too few weekdays scored to call this recovery")
    }

    /// No planted fitness or fatigue days exist, so the strength fit is only
    /// emitted and held to its own grid and range.
    func testStrengthFitStaysInsideItsRange() throws {
        for id in Self.ids {
            let a = try athlete(id)
            let h = try FleetConverter.convert(a)
            let fit = try XCTUnwrap(FleetReplay.userModel(h)).strength
            print("[1.12] \(id) strength: learned \(fit.isLearned), fitness \(fmt(fit.params.fitnessDays)) d"
                  + " in \(fmt(fit.fitnessDaysRange.lowerBound))...\(fmt(fit.fitnessDaysRange.upperBound)),"
                  + " fatigue \(fmt(fit.params.fatigueDays)) d"
                  + " in \(fmt(fit.fatigueDaysRange.lowerBound))...\(fmt(fit.fatigueDaysRange.upperBound)),"
                  + " \(fit.observations) obs, \(fit.qualifyingWeeks) weeks")
            XCTAssertTrue(fit.fitnessDaysRange.contains(fit.params.fitnessDays), id)
            XCTAssertTrue(fit.fatigueDaysRange.contains(fit.params.fatigueDays), id)
            XCTAssertTrue(StrengthRateFit.fitnessDaysBounds.contains(fit.fitnessDaysRange.lowerBound)
                          && StrengthRateFit.fitnessDaysBounds.contains(fit.fitnessDaysRange.upperBound), id)
            XCTAssertTrue(StrengthRateFit.fatigueDaysBounds.contains(fit.fatigueDaysRange.lowerBound)
                          && StrengthRateFit.fatigueDaysBounds.contains(fit.fatigueDaysRange.upperBound), id)
        }
    }

    private func fmt(_ x: Double) -> String { String(format: "%.2f", x) }
}
