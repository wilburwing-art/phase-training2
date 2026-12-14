// PlanArcProjectionTests.swift — program quality 1.3: PlanArc.project, the
// forward view of the arc deload that the year calendar and the single deload
// clock read.

import XCTest
@testable import PhaseTraining

final class PlanArcProjectionTests: XCTestCase {

    private var cal: Calendar { Calendar.current.mondayFirst }

    /// Monday 2026-05-11 00:00 local, shifted by whole weeks.
    private func monday(_ weekOffset: Int = 0) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        let base = cal.date(from: c)!
        return cal.date(byAdding: .weekOfYear, value: weekOffset, to: base)!
    }

    /// History of past weeks: each entry is (week offset, sessions done) for a
    /// four-lift-day plan. Four done is a build week, zero is not.
    private func history(_ weeks: [(Int, Int)]) -> ([WeekPlanSnapshot], [SavedSession]) {
        var snaps: [WeekPlanSnapshot] = []
        var sessions: [SavedSession] = []
        for (offset, done) in weeks {
            let weekStart = monday(offset)
            let days = (0..<7).map { i -> DayPlan in
                let kind: DayKind = i < 4 ? .lift : .rest
                return DayPlan(date: cal.date(byAdding: .day, value: i, to: weekStart)!,
                               kind: kind, title: kind == .lift ? "Push day" : "Rest",
                               routineId: nil, generatedWorkout: nil)
            }
            var ids: [TimeInterval] = []
            for i in 0..<done {
                let start = cal.date(byAdding: .day, value: i, to: weekStart)!
                    .addingTimeInterval(18 * 3_600)
                let s = SavedSession(templateId: "t", name: "Push day", category: "lift",
                                     startTime: start, exercises: [], feel: nil, note: nil,
                                     endTime: start.addingTimeInterval(3_600), duration: 3_600)
                sessions.append(s)
                ids.append(s.id)
            }
            snaps.append(WeekPlanSnapshot(
                weekStart: weekStart,
                plan: WeekPlan(days: days, generatedAt: weekStart, inputsHash: "arc"),
                actualSessionIDs: ids,
                capturedAt: weekStart.addingTimeInterval(7 * 86_400)))
        }
        return (snaps, sessions)
    }

    private func deloadIndices(_ weeks: [ArcWeek]) -> [Int] {
        weeks.enumerated().filter { $0.element.deloadWeek }.map(\.offset)
    }

    // MARK: - Week 0 is today's signal

    func test_weekZero_equalsTodaysSignal() {
        let cases: [(String, [(Int, Int)], Date?)] = [
            ("three build weeks", [(-3, 4), (-2, 4), (-1, 4)], nil),
            ("two build weeks", [(-2, 4), (-1, 4)], nil),
            ("streak broken", [(-3, 4), (-2, 0), (-1, 4)], nil),
            ("inside cooldown", [(-3, 4), (-2, 4), (-1, 4)], monday(-2)),
            ("cooldown over", [(-3, 4), (-2, 4), (-1, 4)], monday(-5)),
            ("new user", [], nil),
        ]
        for (name, weeks, lastDeload) in cases {
            let (snaps, sessions) = history(weeks)
            let signal = PlanArc.signal(snapshots: snaps, sessions: sessions,
                                        currentWeekStart: monday(0),
                                        lastDeloadWeekStart: lastDeload, calendar: cal)
            let projected = PlanArc.project(snapshots: snaps, sessions: sessions,
                                            from: monday(0), lastDeloadWeekStart: lastDeload,
                                            weeks: 8, calendar: cal)
            XCTAssertEqual(projected.count, 8, name)
            XCTAssertEqual(projected[0].deloadWeek, signal == .deload, name)
        }
    }

    func test_weekZero_followsTheStoredChoice() {
        let (snaps, sessions) = history([(-3, 4), (-2, 4), (-1, 4)])
        let declined = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                       currentChoice: .declined, weeks: 4, calendar: cal)
        // Declined: train normally this week, and the arc asks again next week.
        XCTAssertEqual(deloadIndices(declined), [1])

        let test = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                   currentChoice: .testWeek, weeks: 1, calendar: cal)
        XCTAssertEqual(test[0], ArcWeek(deloadWeek: true, startsCooldown: true, testWeek: true))
    }

    // MARK: - Cadence

    func test_deloadsAfterEveryThirdBuildWeek() {
        let (snaps, sessions) = history([(-3, 4), (-2, 4), (-1, 4)])
        let projected = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                        weeks: 12, calendar: cal)
        XCTAssertEqual(deloadIndices(projected), [0, 4, 8])
        XCTAssertTrue(projected.filter(\.deloadWeek).allSatisfy(\.startsCooldown))
        XCTAssertFalse(projected.contains { $0.testWeek })
    }

    func test_newUser_firstDeloadAfterThreeKeptWeeks() {
        let projected = PlanArc.project(snapshots: [], sessions: [], from: monday(0),
                                        weeks: 12, calendar: cal)
        XCTAssertEqual(deloadIndices(projected), [3, 7, 11])
    }

    func test_cooldownHoldsTheFirstDeload() {
        // Three build weeks, but the last deload was two weeks ago: the arc
        // waits until the cooldown ends at week 2.
        let (snaps, sessions) = history([(-3, 4), (-2, 4), (-1, 4)])
        let projected = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                        lastDeloadWeekStart: monday(-2), weeks: 8, calendar: cal)
        XCTAssertEqual(deloadIndices(projected), [2, 6])
    }

    func test_testWeeksOptIn_marksEveryDeloadAsTest() {
        let (snaps, sessions) = history([(-3, 4), (-2, 4), (-1, 4)])
        let projected = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                        testWeeks: true, weeks: 8, calendar: cal)
        XCTAssertEqual(projected.enumerated().filter { $0.element.testWeek }.map(\.offset), [0, 4])
    }

    // MARK: - Tones

    func test_recoveryWeek_resetsTheCount() {
        // One non-build week then one build week: streak 1 going in.
        let (snaps, sessions) = history([(-2, 0), (-1, 4)])
        let plain = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                    weeks: 12, calendar: cal)
        XCTAssertEqual(deloadIndices(plain), [2, 6, 10])

        let recovery = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                       tones: [.recovery], weeks: 12, calendar: cal)
        XCTAssertEqual(recovery[0], ArcWeek(deloadWeek: false, startsCooldown: false))
        XCTAssertEqual(deloadIndices(recovery), [4, 8])
    }

    func test_recoveryToneOnTheDeloadWeek_isTheDeload() {
        let (snaps, sessions) = history([(-3, 4), (-2, 4), (-1, 4)])
        let projected = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                        tones: [.recovery], weeks: 8, calendar: cal)
        XCTAssertEqual(projected[0], ArcWeek(deloadWeek: false, startsCooldown: true))
        XCTAssertEqual(deloadIndices(projected), [4])
    }

    func test_buildToneDefersTheDeloadOneWeek() {
        let (snaps, sessions) = history([(-3, 4), (-2, 4), (-1, 4)])
        let projected = PlanArc.project(snapshots: snaps, sessions: sessions, from: monday(0),
                                        tones: [.build], weeks: 8, calendar: cal)
        XCTAssertEqual(deloadIndices(projected), [1, 5])
    }

    func test_zeroWeeks_isEmpty() {
        XCTAssertTrue(PlanArc.project(snapshots: [], sessions: [], from: monday(0),
                                      weeks: 0, calendar: cal).isEmpty)
    }
}
