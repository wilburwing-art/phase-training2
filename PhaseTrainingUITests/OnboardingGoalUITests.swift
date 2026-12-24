import XCTest

/// The goal is offered on the onboarding seasons step. Picking one carries
/// into the first plan and retires the Week goal chip; leaving the default
/// keeps the chip (covered by SetupGoalHistoryUITests).
final class OnboardingGoalUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_pickingGoalInOnboarding_retiresGoalChip() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-reset"]
        app.launch()
        step(app, "onboarding-continue-welcome")
        let sport = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'onboarding-sport-'")).firstMatch
        XCTAssertTrue(sport.waitForExistence(timeout: UIWait.appear))
        sport.tap()
        step(app, "onboarding-continue-sports")

        let strength = app.buttons["onboarding-goal-strength"]
        XCTAssertTrue(strength.waitForExistence(timeout: UIWait.appear), "the seasons step offers the goal")
        app.scrollUntilHittable(strength)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "onboarding-goal"
        shot.lifetime = .keepAlways
        add(shot)
        strength.tap()

        step(app, "onboarding-continue-sportSeasons")
        step(app, "onboarding-health-off")
        step(app, "onboarding-continue-health")
        // The consent step exists only in a build that carries a coach token.
        // CI and beta builds have none, and there Health's Continue finishes.
        let consentOff = app.buttons["onboarding-consent-off"]
        if app.firstToAppear([consentOff, app.tabBars.buttons["Week"]]) == consentOff {
            consentOff.tap()
            step(app, "onboarding-continue-coachConsent")
        }

        let week = app.tabBars.buttons["Week"]
        XCTAssertTrue(week.waitForExistence(timeout: UIWait.appear))
        week.tap()
        XCTAssertTrue(app.buttons["assumption-chip-availability"].waitForExistence(timeout: UIWait.appear),
                      "the assumption chips render")
        assertSoon(!app.buttons["assumption-chip-goal"].exists, "a goal picked in onboarding is stated")
    }

    private func step(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = UIWait.appear) {
        let b = app.buttons[id]
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "'\(id)' should appear")
        b.tap()
    }
}
