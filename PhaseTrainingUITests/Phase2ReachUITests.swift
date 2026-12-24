import XCTest

/// Gap pass 2026-10-31, phase 2: the history check without an import, and the
/// plate calculator from a barbell exercise in Log.
final class Phase2ReachUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Native sessions only, one of them 100 days back: a break, no import.
    func test_historyCheckShowsOnProgressWithoutAnImport() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-progress-demo"]
        app.launch()
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear))
        progress.tap()

        let link = app.buttons["progress-history-check"]
        app.scrollUntilHittable(link)
        assertSoon(link.exists, "a native-only history with a break shows the check")
        assertSoon(link.label.contains("break"), link.label)
        link.tap()
        XCTAssertTrue(app.staticTexts["BREAKS LONGER THAN 8 WEEKS"].waitForExistence(timeout: UIWait.appear))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "history-check-from-progress"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func test_plateCalculatorOpensFromABarbellExerciseInLog() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-supersets-demo"]
        app.launch()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))

        // Bench Press is a barbell lift, so its menu has the calculator.
        app.openMenu(on: app.staticTexts["log-exercise-name-0"], item: "Plate calculator").tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(field.value as? String, "135", "the next set's weight is pre-filled")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "plate-from-log"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Done"].tap()

        // DB Row needs no bar, so its menu has no plate calculator. Checked
        // last: an open context menu covers the rows around it.
        let row = app.staticTexts["log-exercise-name-1"]
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        row.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Show details"].waitForExistence(timeout: UIWait.appear))
        assertSoon(!app.buttons["Plate calculator"].exists)
    }
}
