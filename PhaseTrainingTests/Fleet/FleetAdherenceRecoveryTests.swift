// FleetAdherenceRecoveryTests.swift — does `AdherenceModel` recover the
// weekday attendance the simulator planted? (backlog 2026-12 user model 1.12)
//
// Fixtures: fleet-v2-52w-s1-a-000{1..5}.json are eval-rig fleet-v2 output,
// `fleet simulate --generator v2 -n 5 -w 52 -s 1 --readiness ff-sleep-stress
// --mix population=1,near-overrun=1,near-drop=1,control-overrun=1,control-drop=1`
// (parameters_sha256 82f5c07f…), one athlete per archetype.
//
// What is planted. `truth.attendance_p` holds each day's draw probability:
// base + `attendance.trend_per_26w` x day / 182 clamped to 0.02...0.99, or
// the burst chain's on or off rate for a bursty athlete, then replaced or
// lowered on trip, illness, injury and sport-block days. So each weekday's
// planted rate is the mean of `attendance_p` over its clean planned days (no
// `travel`, outside every `life_events` window) in the model's 90-day
// window, and the model is built from those clean days only. A bursty
// athlete's `attendance_by_weekday` is a flat base no day was drawn at, so
// it is not read here (backlog 1.15).
//
// What is scored (backlog 1.14, Phase 0 "Adherence shrinkage" answered B).
// The model shrinks each weekday toward the pooled rate by 12 pseudo-days, so
// a planted 0.32 Monday with 12 samples reads about 0.6. The test scores the
// raw weekday rate (happened / samples) against the planted rate, and checks
// that a weekday carries at least one weak slot when both its planted rate
// and its raw sample sit `weakMargin`+ under the pooled rate. Planted weak
// alone is not enough: a-0002 Saturday is planted 0.54 against a pooled 0.72
// and its 13 draws came out 10 kept (0.77), so no model could flag it.
//
// Tolerance per weekday: the larger of 0.10 and 2 binomial standard errors at
// the planted rate and that weekday's clean count. Weekdays with fewer than
// 10 clean planned days are printed and not scored.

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
    private static let knownMisses: [String: String] = [:]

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
        var plantedWeak = 0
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

            let pAttend = try XCTUnwrap(a.truth.attendanceP, "\(id): truth carries no attendance_p")
            XCTAssertEqual(pAttend.count, h.dates.count, "\(id): one attendance_p per day")
            let bursty = a.truth.habits.contains("bursty-attendance")
            let pooled = model.adherence.pooled.rate
            let weakWeekdays = Set(model.adherence.weakSlots().map(\.slot.weekday))
            print("[1.12] \(id) \(a.persona): trend \(fmt(trend))/26w\(bursty ? ", bursty" : ""),"
                  + " pooled \(fmt(pooled))")
            for weekday in Weekday.allCases {
                let key = Self.weekdayKeys[weekday]!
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
                    let index = calendar.dateComponents([.day], from: first, to: d).day ?? 0
                    return pAttend[index]
                }.reduce(0, +) / Double(days.count)
                let tolerance = max(Self.toleranceFloor,
                                    2 * (planted * (1 - planted) / Double(days.count)).squareRoot())
                let rate = try XCTUnwrap(model.adherence.weekdays[weekday], "\(id) \(key): no rate")
                let raw = Double(rate.happened) / Double(rate.samples)
                let miss = abs(raw - planted)
                let isWeak = pooled - planted >= AdherenceModel.weakMargin
                    && pooled - raw >= AdherenceModel.weakMargin
                print("[1.12]   \(key): planted \(fmt(planted)) raw \(rate.happened)/\(rate.samples) = \(fmt(raw))"
                      + " (shrunk \(fmt(rate.rate))) tolerance \(fmt(tolerance)) miss \(fmt(miss))"
                      + (isWeak ? ", weak, flagged \(weakWeekdays.contains(weekday))" : ""))
                scored += 1
                let label = "\(id) \(key)"
                if isWeak {
                    plantedWeak += 1
                    XCTAssertTrue(weakWeekdays.contains(weekday),
                                  "\(label): planted \(fmt(planted)) and raw \(fmt(raw)) sit under pooled"
                                  + " \(fmt(pooled)) and no weak slot names this weekday")
                }
                let message = "\(label): planted \(fmt(planted)), raw \(fmt(raw))"
                let check = { XCTAssertLessThanOrEqual(miss, tolerance, message) }
                if let reason = Self.knownMisses[label] {
                    XCTExpectFailure(reason, strict: true) { check() }
                } else {
                    check()
                }
            }
        }
        XCTAssertGreaterThanOrEqual(scored, 12, "too few weekdays scored to call this recovery")
        XCTAssertGreaterThanOrEqual(plantedWeak, 1, "no weak weekday, so the weak-slot check ran on nothing")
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
