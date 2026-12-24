import XCTest

/// Timed prescriptions show as written in Log, the hold timer runs a set,
/// and the finger-strength card logs a max-hang test.
final class HoldTimerUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// HOLD ends by itself, so it stays up 10 minutes here. With a 5 s hold
    /// a slow runner still missed it: in main run 44400746247 the screen
    /// already read SET COMPLETE when the check ran out.
    func test_getReadyHandsOverToTheHold() {
        let app = openHoldTimer(hangSeconds: 600)
        app.buttons["hold-timer-start"].tap()
        XCTAssertTrue(app.staticTexts["HOLD"].waitForExistence(timeout: UIWait.appear), "get ready hands over to the hold")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "hold-timer-hang"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func test_holdTimerRunsASetAndMarksItDone() {
        let app = openHoldTimer(hangSeconds: 1)
        app.buttons["hold-timer-start"].tap()
        // The finished screen stays until a tap.
        let done = app.buttons["hold-timer-mark-done"]
        XCTAssertTrue(done.waitForExistence(timeout: UIWait.appear))
        done.tap()

        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))
        assertSoon(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "1/8 sets")).firstMatch.exists,
                   "the timer marked one set done")
    }

    private func openHoldTimer(hangSeconds: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-hang-demo",
                                "--ui-test-hold-seconds=1", "--ui-test-hang-seconds=\(hangSeconds)",
                                "--ui-test-suppress-auto-rest"]
        app.launch()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))

        let label = app.staticTexts["log-reps-label-0"]
        XCTAssertTrue(label.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(label.label, "Target: 8s hold", "the hold reads as a hold, not 8 reps")
        assertSoonEqual(app.staticTexts["log-reps-label-1"].label, "Target: 6 hangs (7s on / 3s off)")

        app.buttons["log-hold-timer-0"].tap()
        XCTAssertTrue(app.buttons["hold-timer-start"].waitForExistence(timeout: UIWait.appear))
        return app
    }

    func test_fingerCardLogsAMaxHang() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-climber"]
        app.launch()
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear))
        progress.tap()

        let latest = app.staticTexts["progress-finger-latest"]
        app.scrollUntilHittable(latest)
        assertSoonEqual(latest.label, "129% of body weight")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "finger-card"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["progress-finger-log"].tap()
        let added = app.textFields["max-hang-added"]
        XCTAssertTrue(added.waitForExistence(timeout: UIWait.appear))
        // The seeded climber uses pounds: 62 lb is 28.1 kg, so (70 + 28.1) / 70.
        added.typeText("62")
        XCTAssertTrue(app.staticTexts["max-hang-preview"].waitForExistence(timeout: UIWait.appear))
        app.buttons["max-hang-save"].tap()
        XCTAssertTrue(latest.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(latest.label, "140% of body weight", "the new test is the latest")
    }
}
