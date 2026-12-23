import XCTest
@testable import PhaseTraining

/// TrainingMemory.weeksInCurrentPhase + daysUntilPeak feed the generator, the
/// widget and the day preview. These guards lock the math so it cannot drift
/// to "Week 0" or skip weeks because of rounding.
final class SeasonPhaseTimelineTests: XCTestCase {

    func test_weeksInCurrentPhase_nilWhenNeitherTimestampSet() {
        // Pre-onboarding: no phaseStartedAt and no onboardedAt. Counter
        // hides until the user actually completes onboarding.
        var mem = TrainingMemory()
        mem.phaseStartedAt = nil
        mem.onboardedAt = nil
        XCTAssertNil(mem.weeksInCurrentPhase)
    }

    /// Monday 2026-11-09 00:00 local, `days` later.
    private func day(_ days: Int, hour: Int = 0) -> Date {
        let cal = Calendar.current
        let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: hour))!
        return cal.date(byAdding: .day, value: days, to: monday)!
    }

    func test_weeksInCurrentPhase_fallsBackToOnboardedAt() {
        // Build-103 fallback: existing installs that haven't re-picked a
        // phase since updating still get a counter, anchored to onboarding.
        var mem = TrainingMemory()
        mem.planClock = day(0)
        mem.phaseStartedAt = nil
        mem.onboardedAt = day(-14)
        XCTAssertEqual(mem.weeksInCurrentPhase, 3)
    }

    func test_weeksInCurrentPhase_prefersPhaseStartedAtOverOnboardedAt() {
        // When both are set, phaseStartedAt wins: the user has re-picked
        // their phase after onboarding, and the counter should reflect the
        // current block, not their lifetime in the app.
        var mem = TrainingMemory()
        mem.planClock = day(0)
        mem.onboardedAt = day(-90)
        mem.phaseStartedAt = day(-7)
        XCTAssertEqual(mem.weeksInCurrentPhase, 2)
    }

    /// Whole training weeks count: a phase begun mid-week is in week 1 for
    /// the rest of that week and all of the next one.
    func test_weeksInCurrentPhase_countsFromTheWeekStart() {
        var mem = TrainingMemory()
        mem.planClock = day(0)
        for (start, week) in [(3, 1), (0, 1), (-1, 1), (-6, 1), (-7, 2), (-13, 2), (-14, 3), (-21, 4)] {
            mem.phaseStartedAt = day(start)
            XCTAssertEqual(mem.weeksInCurrentPhase, week, "phase began \(start) days from Monday")
        }
    }

    func test_weeksInCurrentPhase_isTheSameEveryDayOfTheWeek() {
        var mem = TrainingMemory()
        for start in -13 ... -7 {
            // An afternoon stamp counts as its whole day.
            mem.phaseStartedAt = day(start, hour: 15)
            for offset in 0..<7 {
                for hour in [0, 20] {
                    mem.planClock = day(offset, hour: hour)
                    XCTAssertEqual(mem.weeksInCurrentPhase, 2, "start \(start), day \(offset), hour \(hour)")
                }
            }
        }
    }

    /// Without a plan clock the counter reads the week holding now.
    func test_weeksInCurrentPhase_withoutAClock_readsThisWeek() {
        var mem = TrainingMemory()
        mem.phaseStartedAt = Calendar.current.date(byAdding: .day, value: -21, to: Date().startOfTrainingWeek())
        XCTAssertEqual(mem.weeksInCurrentPhase, 4)
    }

    func test_daysUntilPeak_nilWhenNoPeak() {
        var mem = TrainingMemory()
        mem.peakDate = nil
        XCTAssertNil(mem.daysUntilPeak)
    }

    func test_daysUntilPeak_countsForward() {
        var mem = TrainingMemory()
        let cal = Calendar.current
        mem.peakDate = cal.date(byAdding: .day, value: 14, to: Date())
        // Allow a 1-day fudge — the relative diff can land 13 or 14 depending
        // on time-of-day rounding around the boundary.
        let d = mem.daysUntilPeak ?? 0
        XCTAssertTrue(d == 13 || d == 14, "expected 13-14, got \(d)")
    }

    func test_daysUntilPeak_negativeAfterPeak() {
        var mem = TrainingMemory()
        let cal = Calendar.current
        mem.peakDate = cal.date(byAdding: .day, value: -3, to: Date())
        let d = mem.daysUntilPeak ?? 0
        XCTAssertTrue(d == -3 || d == -2, "expected -3 to -2, got \(d)")
    }

    func test_bodyWeightLog_codableRoundTrip() throws {
        var mem = TrainingMemory()
        let now = Date()
        mem.bodyWeightLog = [
            BodyWeightEntry(date: now.addingTimeInterval(-86400 * 14), weightKg: 80.0),
            BodyWeightEntry(date: now.addingTimeInterval(-86400 * 7),  weightKg: 79.5, note: "post-cut"),
            BodyWeightEntry(date: now, weightKg: 79.1),
        ]
        mem.weightKg = 79.1
        // Calendar days, not 21 x 86,400 s: across a DST change that lands on
        // day 20 and reads as week 3 (failed on 2026-11-01).
        mem.phaseStartedAt = Calendar.current.date(byAdding: .day, value: -21, to: now.startOfTrainingWeek())
        mem.defaultSeason = .preSeason

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(mem)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(TrainingMemory.self, from: data)

        XCTAssertEqual(decoded.bodyWeightLog.count, 3)
        XCTAssertEqual(decoded.bodyWeightLog[1].note, "post-cut")
        XCTAssertEqual(decoded.weightKg, 79.1)
        XCTAssertEqual(decoded.defaultSeason, .preSeason)
        XCTAssertEqual(decoded.weeksInCurrentPhase, 4)
    }

    func test_schemaVersion_bumpedTo7() {
        let mem = TrainingMemory()
        XCTAssertEqual(mem.schemaVersion, 7)
    }
}
