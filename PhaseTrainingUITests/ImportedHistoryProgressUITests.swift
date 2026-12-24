import XCTest

/// Imported workouts show in Progress (recent sessions, PR feed) and in
/// History as read-only rows.
final class ImportedHistoryProgressUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_importedWorkoutsShowInProgressAndHistory() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-imported-history"]
        app.launch()

        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear))
        progress.tap()

        let seeAll = app.buttons["progress-see-all-sessions"]
        app.scrollUntilHittable(seeAll)
        assertSoon(seeAll.isHittable, "imported workouts fill the recent sessions card")
        assertSoon(!app.staticTexts["No PRs yet. Beat any prior set to land one."].exists,
                       "imported bests land in the PR feed")
        let progressShot = XCTAttachment(screenshot: app.screenshot())
        progressShot.name = "progress-imported"
        progressShot.lifetime = .keepAlways
        add(progressShot)

        seeAll.tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UIWait.appear))
        let toggle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-toggle-")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: UIWait.appear))
        toggle.tap()
        XCTAssertTrue(app.staticTexts["Imported from Fitbod"].waitForExistence(timeout: UIWait.appear))
        assertSoon(!(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-edit-")).firstMatch.exists),
                       "imported workouts are read-only")
        let historyShot = XCTAttachment(screenshot: app.screenshot())
        historyShot.name = "history-imported"
        historyShot.lifetime = .keepAlways
        add(historyShot)
    }
}
