import XCTest
@testable import PhaseTraining

final class ReviewPromptPolicyTests: XCTestCase {

    private var suiteName = ""

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func freshDefaults(_ test: String = #function) -> UserDefaults {
        suiteName = "ReviewPromptPolicyTests.\(test)"
        let d = UserDefaults(suiteName: suiteName)!
        d.removePersistentDomain(forName: suiteName)
        return d
    }

    func test_twoCompletedWeeks_neverPrompted_noPrompt() {
        let policy = ReviewPromptPolicy(defaults: freshDefaults())
        XCTAssertFalse(policy.shouldPrompt(completedWeeks: 2, appVersion: "1.0"))
    }

    func test_threeCompletedWeeks_neverPrompted_prompts() {
        let policy = ReviewPromptPolicy(defaults: freshDefaults())
        XCTAssertTrue(policy.shouldPrompt(completedWeeks: 3, appVersion: "1.0"))
    }

    func test_afterMarkPrompted_sameVersion_noPrompt() {
        let policy = ReviewPromptPolicy(defaults: freshDefaults())
        policy.markPrompted(appVersion: "1.0")
        XCTAssertFalse(policy.shouldPrompt(completedWeeks: 4, appVersion: "1.0"))
    }

    func test_newVersion_afterPrompt_prompts() {
        let policy = ReviewPromptPolicy(defaults: freshDefaults())
        policy.markPrompted(appVersion: "1.0")
        XCTAssertTrue(policy.shouldPrompt(completedWeeks: 4, appVersion: "1.1"))
    }

    // MARK: completedWeeks

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    /// Fixed Monday, 2026-11-23 12:00 UTC.
    private var today: Date { Date(timeIntervalSince1970: 1_795_262_400) }

    private func weekStart(weeksAgo: Int) -> Date {
        let monday = today.startOfTrainingWeek(calendar: cal)
        return cal.date(byAdding: .day, value: -7 * weeksAgo, to: monday)!
    }

    private func snapshot(weeksAgo: Int) -> WeekPlanSnapshot {
        let start = weekStart(weeksAgo: weeksAgo)
        let days = (0..<7).map { i in
            DayPlan(date: cal.date(byAdding: .day, value: i, to: start)!,
                    kind: i < 3 ? .lift : .rest, title: "t", routineId: nil,
                    generatedWorkout: nil, generatedReason: "test")
        }
        let plan = WeekPlan(days: days, generatedAt: today, inputsHash: "test")
        return WeekPlanSnapshot.capture(plan, sessions: [],
                                        now: start.addingTimeInterval(3600), calendar: cal)
    }

    private func session(weeksAgo: Int, dayOffset: Int = 1) -> SavedSession {
        let d = cal.date(byAdding: .day, value: dayOffset, to: weekStart(weeksAgo: weeksAgo))!
            .addingTimeInterval(9 * 3600)
        return SavedSession(templateId: "t", name: "Workout", category: "",
                            startTime: d, exercises: [], feel: nil, note: nil,
                            endTime: d.addingTimeInterval(3600), duration: 3600)
    }

    func test_completedWeeks_ignoresCurrentWeekAndEmptyPastWeek() {
        let snaps = [snapshot(weeksAgo: 0), snapshot(weeksAgo: 1), snapshot(weeksAgo: 2)]
        let sessions = [session(weeksAgo: 0), session(weeksAgo: 1)]
        let n = ReviewPromptPolicy.completedWeeks(snapshots: snaps, sessions: sessions,
                                                  today: today, calendar: cal)
        XCTAssertEqual(n, 1)
    }

    func test_completedWeeks_countsEveryWeekWithSessions() {
        let snaps = (1...5).map { snapshot(weeksAgo: $0) }
        let sessions = (1...5).map { session(weeksAgo: $0) }
        let n = ReviewPromptPolicy.completedWeeks(snapshots: snaps, sessions: sessions,
                                                  today: today, calendar: cal)
        XCTAssertEqual(n, 5)
    }

    // MARK: FeedbackMail

    func test_feedbackBody_containsDiagnostics() {
        let body = FeedbackMail.body(appVersion: "1.2", build: "150",
                                     deviceModel: "iPhone17,1", osVersion: "26.2")
        XCTAssertTrue(body.contains("1.2"))
        XCTAssertTrue(body.contains("150"))
        XCTAssertTrue(body.contains("iPhone17,1"))
        XCTAssertTrue(body.contains("26.2"))
    }

    func test_mailtoURL_parsesWithRecipientAndEncodedSubject() throws {
        let url = try XCTUnwrap(FeedbackMail.mailtoURL(appVersion: "1.2", build: "150",
                                                       deviceModel: "iPhone17,1", osVersion: "26.2"))
        XCTAssertEqual(url.scheme, "mailto")
        let comps = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(comps.path, FeedbackMail.recipient)
        XCTAssertEqual(comps.queryItems?.first(where: { $0.name == "subject" })?.value,
                       FeedbackMail.subject)
        XCTAssertFalse(url.absoluteString.contains(" "))
    }
}
