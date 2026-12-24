import XCTest

/// Progress opens an exercise's strength card from TOP EXERCISES, and See all
/// lifts lists every lift.
final class YourLiftsUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_topExerciseOpensStrength_andSeeAllListsLifts() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-imported-history"]
        app.launch()

        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear))
        progress.tap()

        let row = app.buttons["progress-top-exercise-Barbell Back Squat"]
        app.scrollUntilHittable(row)
        assertSoon(row.isHittable, "the top exercise row is a button")
        assertSoon(row.label.contains("est max"), "row meta carries the estimate: \(row.label)")
        row.tap()
        XCTAssertNotNil(app.firstToAppear([app.otherElements["exercise-strength"], app.staticTexts["strength-estimate"]]),
                      "the row opens the strength card")
        app.buttons["Done"].firstMatch.tap()

        let seeAll = app.buttons["progress-see-all-lifts"]
        XCTAssertTrue(seeAll.waitForExistence(timeout: UIWait.appear))
        seeAll.tap()
        XCTAssertTrue(app.buttons["your-lifts-row-Barbell Back Squat"].waitForExistence(timeout: UIWait.appear))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "your-lifts"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
