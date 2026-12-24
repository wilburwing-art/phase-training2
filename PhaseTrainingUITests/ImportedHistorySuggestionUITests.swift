import XCTest

/// An exercise with imported history and no native log gets a weight from
/// proven strength: 100 kg x 5 (220.5 lb) at 5 reps, stepped up 2.5% like
/// the plan note: 226.0 -> 225 lb.
final class ImportedHistorySuggestionUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_importedOnlyExercise_showsAFromHistorySuggestion() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset",
                                "--seed-supersets-demo", "--seed-imported-history"]
        app.launch()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))

        let pill = app.staticTexts["SUGGESTED · 225 lbs · from history"]
        app.scrollUntilHittable(pill)
        XCTAssertTrue(pill.waitForExistence(timeout: UIWait.appear),
                      "Back Squat should show the history suggestion")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "log-from-history"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
