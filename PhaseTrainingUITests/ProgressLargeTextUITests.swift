// ProgressLargeTextUITests.swift: the Progress cards at the smallest and
// largest accessibility text sizes.
//
// Split from ProgressScreenUITests (program quality 4.20), whose 25 cases
// took 1,503 s in UI run 49792571435. These ten took 789 s of that. A new
// large-text case for a Progress card goes here.

import XCTest

final class ProgressLargeTextUITests: ProgressUITestCase {

    /// Program quality 4.12 and 4.15: the training days grid, the sessions
    /// chart, the top exercises, the History check row and Recent PRs at the
    /// smallest and largest accessibility sizes. The screenshots carry the
    /// wrapping checks. The assertions cover the exercise row, whose chart
    /// moves under its text, and the History check row, which wraps.
    /// One test per size: both sizes in one test ran past the 3 minute
    /// allowance on CI.
    func test_cardsAtTheSmallestAccessibilityTextSize() throws {
        checkCards(at: "AccessibilityM")
    }

    func test_cardsAtTheLargestTextSize() throws {
        checkCards(at: "AccessibilityXXXL")
    }

    private func checkCards(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let historyCheck = app.buttons["progress-history-check"]
        for (header, name) in [(app.staticTexts["TRAINING DAYS"], "days"),
                               (app.staticTexts["SESSIONS / WEEK"], "sessions"),
                               (app.staticTexts["VOLUME / WEEK"], "volume"),
                               (app.staticTexts["TOP EXERCISES"], "exercises"),
                               (historyCheck, "history-check"),
                               (app.staticTexts["RECENT PRs"], "prs")] {
            XCTAssertTrue(header.waitForExistence(timeout: UIWait.appear),
                          "\(name) should render at \(size)" + elementDump(app))
            bringToTop(header, in: app)
            attach(app, name: "progress-\(name)-\(size)")
        }

        let row = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'progress-top-exercise-'")).firstMatch
        assertSoon(row.exists, "a top exercise should render" + elementDump(app))
        if size == "AccessibilityM" {
            // 88 pt with the chart beside a cut meta line, 125 pt stacked.
            XCTAssertGreaterThan(row.frame.height, 110,
                                 "the meta line should wrap with the chart under it")
            // 27 pt on one cut line, 53 pt wrapped to two.
            XCTAssertGreaterThan(historyCheck.frame.height, 40,
                                 "the History check row should wrap")
        }
    }

    /// Program quality 4.17: the recovery card and Recent Sessions at the
    /// smallest and largest accessibility sizes. One card and one size per
    /// test keeps each well inside the 3 minute allowance on CI.
    func test_recoveryAtTheSmallestAccessibilityTextSize() throws {
        checkRecovery(at: "AccessibilityM")
    }

    func test_recoveryAtTheLargestTextSize() throws {
        checkRecovery(at: "AccessibilityXXXL")
    }

    func test_recentSessionsAtTheSmallestAccessibilityTextSize() throws {
        checkRecentSessions(at: "AccessibilityM")
    }

    func test_recentSessionsAtTheLargestTextSize() throws {
        checkRecentSessions(at: "AccessibilityXXXL")
    }

    private func checkRecovery(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let recovery = app.staticTexts["RECOVERY"]
        XCTAssertTrue(recovery.waitForExistence(timeout: UIWait.appear),
                      "the recovery card should render at \(size)" + elementDump(app))
        bringToTop(recovery, in: app)
        attach(app, name: "progress-recovery-stats-\(size)")
        XCTAssertGreaterThanOrEqual(app.staticTexts["FRESH MUSCLE GROUPS"].frame.minY,
                                    app.staticTexts["SINCE LAST WORKOUT"].frame.maxY,
                                    "the two stat tiles should stack")

        let muscles = app.staticTexts["MUSCLE GROUPS"]
        XCTAssertTrue(muscles.waitForExistence(timeout: UIWait.appear),
                      "the recovery list should render at \(size)" + elementDump(app))
        bringToTop(muscles, in: app)
        attach(app, name: "progress-recovery-\(size)")
        // The names with the longest words. They sit next to each other, so
        // one screenshot holds both.
        bringToTop(app.staticTexts["recovery-name-lats"], in: app)
        attach(app, name: "progress-recovery-long-names-\(size)")
        for slug in ["lats", "pec-major-clav"] {
            let name = app.staticTexts["recovery-name-\(slug)"]
            let percent = app.staticTexts["recovery-percent-\(slug)"]
            assertSoon(name.exists && percent.exists, "\(slug) should list" + elementDump(app))
            XCTAssertGreaterThanOrEqual(percent.frame.minY, name.frame.maxY,
                                        "the \(slug) percentage should sit under its name")
        }
    }

    private func checkRecentSessions(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let sessions = app.staticTexts["RECENT SESSIONS"]
        XCTAssertTrue(sessions.waitForExistence(timeout: UIWait.appear), "Recent Sessions should render" + elementDump(app))
        bringToTop(sessions, in: app)
        attach(app, name: "progress-recent-sessions-\(size)")
        let date = app.staticTexts["recent-session-date"].firstMatch
        let name = app.staticTexts["recent-session-name"].firstMatch
        assertSoon(date.exists && name.exists, "a session should list" + elementDump(app))
        XCTAssertGreaterThanOrEqual(name.frame.minY, date.frame.maxY,
                                    "the session name should sit under its date")
    }

    /// Program quality 4.18: the recovery offer and Recent Feedback at the
    /// smallest and largest accessibility sizes, one card and size per test.
    func test_recoveryOfferAtTheSmallestAccessibilityTextSize() throws {
        checkRecoveryOffer(at: "AccessibilityM")
    }

    func test_recoveryOfferAtTheLargestTextSize() throws {
        checkRecoveryOffer(at: "AccessibilityXXXL")
    }

    func test_recentFeedbackAtTheSmallestAccessibilityTextSize() throws {
        checkRecentFeedback(at: "AccessibilityM")
    }

    func test_recentFeedbackAtTheLargestTextSize() throws {
        checkRecentFeedback(at: "AccessibilityXXXL")
    }

    private func checkRecoveryOffer(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let title = app.staticTexts["Capture recovery data"]
        XCTAssertTrue(title.waitForExistence(timeout: UIWait.appear),
                      "the recovery offer should render at \(size)" + elementDump(app))
        bringToTop(title, in: app)
        attach(app, name: "progress-recovery-offer-\(size)")
        let on = app.buttons["progress-recovery-preprompt-on"]
        let off = app.buttons["progress-recovery-preprompt-off"]
        assertSoon(on.exists && off.exists, "both answers should render" + elementDump(app))
        bringToTop(on, in: app)
        attach(app, name: "progress-recovery-offer-buttons-\(size)")
        XCTAssertGreaterThanOrEqual(off.frame.minY, on.frame.maxY,
                                    "Not now should sit under Turn on")
    }

    private func checkRecentFeedback(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)",
                         extra: ["--seed-feedback-demo"])
        openProgress(in: app)

        let title = app.staticTexts["RECENT FEEDBACK"]
        XCTAssertTrue(title.waitForExistence(timeout: UIWait.appear), "Recent Feedback should render" + elementDump(app))
        bringToTop(title, in: app)
        attach(app, name: "progress-recent-feedback-\(size)")
        let hurt = app.staticTexts["recent-feedback-hurt"].firstMatch
        let note = app.staticTexts["recent-feedback-note"].firstMatch
        let date = app.staticTexts["recent-feedback-date"].firstMatch
        assertSoon(hurt.exists && note.exists && date.exists,
                      "the newest entry should list" + elementDump(app))
        bringToTop(note, in: app)
        attach(app, name: "progress-recent-feedback-note-\(size)")
        XCTAssertGreaterThanOrEqual(note.frame.minY, hurt.frame.maxY)
        XCTAssertGreaterThanOrEqual(date.frame.minY, note.frame.maxY,
                                    "the date should sit under the note")
    }

    /// Program quality 4.19: Planned / Done and Weekly Check-ins at the
    /// smallest and largest accessibility sizes, one card and size per test.
    func test_pastWeeksAtTheSmallestAccessibilityTextSize() throws {
        checkPastWeeks(at: "AccessibilityM")
    }

    func test_pastWeeksAtTheLargestTextSize() throws {
        checkPastWeeks(at: "AccessibilityXXXL")
    }

    func test_checkInsAtTheSmallestAccessibilityTextSize() throws {
        checkCheckIns(at: "AccessibilityM")
    }

    func test_checkInsAtTheLargestTextSize() throws {
        checkCheckIns(at: "AccessibilityXXXL")
    }

    private func checkPastWeeks(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)",
                         extra: ["--seed-past-weeks-demo"])
        openProgress(in: app)

        let title = app.staticTexts["PLANNED / DONE"]
        XCTAssertTrue(title.waitForExistence(timeout: UIWait.appear), "Planned / Done should render" + elementDump(app))
        bringToTop(title, in: app)
        attach(app, name: "progress-past-weeks-\(size)")
        // The chart is one element. Eight lines stand taller than
        // the 70 pt bars with a count and a caption under them.
        let chart = app.descendants(matching: .any)["progress-past-weeks"].firstMatch
        assertSoon(chart.exists, "the seeded weeks should list" + elementDump(app))
        XCTAssertGreaterThan(chart.frame.height, 270, "each week should have its own line")
    }

    private func checkCheckIns(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)",
                         extra: ["--seed-past-weeks-demo"])
        openProgress(in: app)

        let title = app.staticTexts["WEEKLY CHECK-INS"]
        XCTAssertTrue(title.waitForExistence(timeout: UIWait.appear), "Weekly Check-ins should render" + elementDump(app))
        bringToTop(title, in: app)
        attach(app, name: "progress-check-ins-\(size)")
        // Each row is one element. The second has a rating and its week, the
        // third only its week. A rating or a week broken inside a word would
        // make the second a line taller. The seeded weeks all have two-digit
        // days, so both weeks wrap the same way.
        let rows = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Week of '"))
        assertSoonEqual(rows.count, 4, "four check-ins should list" + elementDump(app))
        bringToTop(rows.element(boundBy: 1), in: app)
        attach(app, name: "progress-check-ins-rows-\(size)")
        let rated = rows.element(boundBy: 1).frame.height
        let bare = rows.element(boundBy: 2).frame.height
        XCTAssertLessThan(rated - bare, 15, "the rating and its week should break only between words")
    }
}
