// SkipStreakTests.swift — PR 10D of the weekly-coach roadmap.
//
// Coverage:
//   - detect(): 3+ misses on a weekday = streak; 2 = not; window
//     filtering; multiple streaks ranked by count.

import XCTest
@testable import PhaseTraining

final class SkipStreakTests: XCTestCase {

    private var cal: Calendar { Calendar.current.mondayFirst }

    private func monday(_ weekOffset: Int = 0) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        let base = cal.date(from: c)!
        return cal.date(byAdding: .weekOfYear, value: weekOffset, to: base)!
    }

    /// A Tuesday miss, N weeks ago.
    private func miss(weeksAgo: Int, title: String? = "Push day") -> MissedWorkoutEntry {
        let tuesday = cal.date(byAdding: .day, value: 1, to: monday(-weeksAgo))!
        return MissedWorkoutEntry(
            date: tuesday, plannedKind: .lift, plannedTitle: title,
            resolution: .dropped
        )
    }

    // MARK: - detect

    func test_detect_streakAtThreeMisses() {
        let streaks = SkipStreakDetector.detect(missedWorkouts: [
            miss(weeksAgo: 1), miss(weeksAgo: 2), miss(weeksAgo: 3),
        ], now: monday())
        XCTAssertEqual(streaks.count, 1)
        XCTAssertEqual(streaks.first?.weekday, .tuesday)
        XCTAssertEqual(streaks.first?.missCount, 3)
    }

    func test_detect_noStreakAtTwo() {
        let streaks = SkipStreakDetector.detect(missedWorkouts: [
            miss(weeksAgo: 1), miss(weeksAgo: 2),
        ], now: monday())
        XCTAssertTrue(streaks.isEmpty)
    }

    func test_detect_windowFiltersOldMisses() {
        // 3 misses but one is outside the 90-day window.
        let far = cal.date(byAdding: .day, value: 1, to: monday(-16))! // ~16 weeks back
        let streaks = SkipStreakDetector.detect(missedWorkouts: [
            miss(weeksAgo: 1), miss(weeksAgo: 2),
            MissedWorkoutEntry(date: far, plannedKind: .lift,
                               plannedTitle: "Push", resolution: .dropped),
        ], now: monday())
        XCTAssertTrue(streaks.isEmpty)
    }

    func test_detect_ranksWorstStreakFirst() {
        // 3 Tuesday misses, 4 Thursday misses → Thursday first.
        var entries = [miss(weeksAgo: 1), miss(weeksAgo: 2), miss(weeksAgo: 3)]
        for w in [1, 2, 3, 4] {
            let thursday = cal.date(byAdding: .day, value: 3, to: monday(-w))!
            entries.append(MissedWorkoutEntry(date: thursday, plannedKind: .lift,
                                              plannedTitle: "Pull", resolution: .dropped))
        }
        let streaks = SkipStreakDetector.detect(missedWorkouts: entries, now: monday())
        XCTAssertEqual(streaks.count, 2)
        XCTAssertEqual(streaks.first?.weekday, .thursday)
        XCTAssertEqual(streaks.first?.missCount, 4)
    }

    // MARK: - MissedWorkoutEntry fixture sanity

    func test_missedEntry_initDefaults() {
        let m = miss(weeksAgo: 1)
        XCTAssertEqual(m.plannedKind, .lift)
        XCTAssertEqual(m.plannedTitle, "Push day")
    }
}
