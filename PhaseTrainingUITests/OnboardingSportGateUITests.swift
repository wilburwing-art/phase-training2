// OnboardingSportGateUITests.swift — the outdoor sport gate opened.
//
// After opening onboarding to authored-served outdoor sports, the Sports step
// must offer snowboarding + mountain biking (distilled authored coverage).
// Since the profile parent fallback (backlog 11e 1.1) golf is plannable through
// its family row, so it is offered too. Launches into a fresh onboarding
// (reset, no --ui-test-onboarded) and inspects the Sports screen.

import XCTest

final class OnboardingSportGateUITests: XCTestCase {

    func test_outdoor_authored_sports_are_selectable_in_onboarding() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-reset"]
        app.launch()

        // Welcome → Sports.
        let welcomeNext = app.buttons["onboarding-continue-welcome"]
        XCTAssertTrue(welcomeNext.waitForExistence(timeout: UIWait.appear), "onboarding should present")
        welcomeNext.tap()

        // Newly-plannable outdoor sports appear as primary-sport options.
        XCTAssertTrue(app.buttons["onboarding-sport-snowboarding"].waitForExistence(timeout: UIWait.appear),
                      "snowboarding should be selectable")
        assertSoon(app.buttons["onboarding-sport-mountain-biking"].exists,
                      "mountain biking should be selectable")
        // Engine-supported sports are still there.
        assertSoon(app.buttons["onboarding-sport-climbing"].exists, "climbing should still be selectable")
        // A family-row sport with routines is offered (11e 1.1).
        assertSoon(app.buttons["onboarding-sport-golf"].exists, "golf is plannable through its family row")
    }
}
