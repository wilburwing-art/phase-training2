import XCTest

/// A 900 lb typo among 225 lb imported squats: History check lists it, and
/// the "from history" suggestion steps up from 225 (230.6 -> 230), not 900.
final class HistoryCheckUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_typoSetIsListed_andKeptOutOfTheSuggestion() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset",
                                "--seed-supersets-demo", "--seed-history-typo"]
        app.launch()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))

        let pill = app.staticTexts["SUGGESTED · 230 lbs · from history"]
        app.scrollUntilHittable(pill)
        assertSoon(pill.exists, "the 900 lb typo must not lift the suggestion")
    }

    func test_historyCheckListsTheTypo() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-history-typo"]
        app.launch()

        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: UIWait.appear))
        profile.tap()
        let health = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Health & Imports")).firstMatch
        app.scrollUntilHittable(health)
        health.tap()

        let row = app.buttons["history-check-row"]
        app.scrollUntilHittable(row)
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        assertSoon(row.label.contains("1 set that looks like a typo"), row.label)
        row.tap()

        let flag = app.staticTexts.matching(identifier: "history-check-flag").firstMatch
        XCTAssertTrue(flag.waitForExistence(timeout: UIWait.appear))
        assertSoon(flag.label.contains("900 lb"), flag.label)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "history-check"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
