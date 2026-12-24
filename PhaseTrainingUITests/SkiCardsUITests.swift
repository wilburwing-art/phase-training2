import XCTest

/// A skier's Progress tab: the season's days on snow, and logging a
/// pre-season ski test.
final class SkiCardsUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    func test_skiSeasonCountsTheLoggedDay_andATestLogs() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-ski-season",
                                "--ui-test-hold-seconds=1"]
        app.launch()
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear))
        progress.tap()

        let days = app.staticTexts["progress-ski-days"]
        app.scrollUntilHittable(days)
        assertSoonEqual(days.label, "1 day", "the seeded ski day, with no Health data in the simulator")

        let log = app.buttons["progress-ski-log"]
        app.scrollUntilHittable(log)
        log.tap()
        let wallSit = app.textFields["ski-test-wall-sit"]
        XCTAssertTrue(wallSit.waitForExistence(timeout: UIWait.appear))
        assertSoon(!app.buttons["ski-test-save"].isEnabled, "an empty test does not save")
        // The hold timer counts a balance test up and writes the seconds in.
        app.buttons["ski-test-balance-left-timer"].tap()
        let start = app.buttons["hold-timer-start"]
        XCTAssertTrue(start.waitForExistence(timeout: UIWait.appear))
        start.tap()
        let count = app.staticTexts["hold-timer-count"]
        // Any count of 1 or more. Waiting for exactly "1" gave the poll a
        // one-second window, which a slow CI runner missed on all three tries.
        assertSoon((Int(count.label) ?? 0) >= 1 && app.buttons["hold-timer-stop"].exists,
                   "the stopwatch counts up after the get-ready")
        app.buttons["hold-timer-stop"].tap()
        let balance = app.textFields["ski-test-balance-left"]
        XCTAssertTrue(balance.waitForExistence(timeout: UIWait.appear))
        XCTAssertGreaterThanOrEqual(Int(balance.value as? String ?? "") ?? 0, 1,
                                    "Stop writes the seconds held into the field; got \(String(describing: balance.value))")

        wallSit.tapAndType("90")
        app.buttons["ski-test-keyboard-done"].tap()
        let hops = app.textFields["ski-test-hops"]
        hops.tapAndType("40")
        app.buttons["ski-test-save"].tap()

        let row = app.staticTexts["progress-ski-wallSit"]
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(row.label, "90s")
        assertSoonEqual(app.staticTexts["progress-ski-lateralHops"].label, "40 in 30s")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ski-cards"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
