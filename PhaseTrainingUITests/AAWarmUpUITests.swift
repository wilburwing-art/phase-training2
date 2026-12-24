import XCTest

/// Runs first in every CI shard (XCTest orders classes by name) and checks
/// nothing about the app. A fresh simulator does its first-use work during the
/// first cases: in 560 shard jobs from 2026-11-19 to 2026-12-24 the first two
/// cases flaked in 80 of 1,120 runs and the cases from the 21st on in 6 of 6,867.
/// This case pays for that work: first launch, keyboard, long-press menu,
/// sheet, alert, scrolling and the tabs.
final class AAWarmUpUITests: XCTestCase {

    func test_warmUpTheSimulator() {
        executionTimeAllowance = 420
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-supersets-demo"]
        app.launch()
        guard app.buttons["log-finish"].waitForExistence(timeout: 120) else { return }

        let weight = app.textFields["log-set-weight-0-1"]
        if weight.waitForExistence(timeout: UIWait.appear) {
            weight.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: UIWait.appear) { weight.typeText("140") }
        }
        let set = app.staticTexts["log-set-num-0-1"]
        if set.exists, set.isHittable {
            set.press(forDuration: 1.0)
            let delete = app.buttons["Delete set"]
            if delete.waitForExistence(timeout: UIWait.appear), delete.isHittable {
                delete.tap()
                let cancel = app.alerts.buttons["Cancel"]
                if cancel.waitForExistence(timeout: UIWait.appear) { cancel.tap() }
            }
        }
        if app.scrollUntilHittable(app.buttons["log-add-exercise"], maxDrags: 8) {
            app.buttons["log-add-exercise"].tap()
            _ = app.textFields["picker-search"].waitForExistence(timeout: UIWait.appear)
        }

        app.terminate()
        app.launchArguments = ["--ui-test-onboarded", "--ui-test-reset", "--seed-progress-demo"]
        app.launch()
        for tab in ["Week", "Library", "Progress", "Profile", "Today"] {
            let button = app.tabBars.buttons[tab]
            if button.waitForExistence(timeout: UIWait.appear) { button.tap() }
        }
    }
}
