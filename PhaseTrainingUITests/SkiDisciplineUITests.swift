import XCTest

/// Onboarding asks a skier how they ski, and Profile shows and edits it.
final class SkiDisciplineUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_pickBackcountryInOnboarding_showsInProfile() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-reset"]
        app.launch()
        step(app, "onboarding-continue-welcome")
        let ski = app.buttons["onboarding-sport-alpine-skiing"]
        XCTAssertTrue(ski.waitForExistence(timeout: UIWait.appear))
        ski.tap()
        step(app, "onboarding-continue-sports")

        let backcountry = app.buttons["onboarding-discipline-backcountry"]
        app.scrollUntilHittable(backcountry)
        assertSoon(backcountry.exists, "a ski primary is asked how they ski")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "onboarding-discipline"
        shot.lifetime = .keepAlways
        add(shot)
        backcountry.tap()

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

        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: UIWait.appear))
        profile.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Discipline")).firstMatch
        app.scrollUntilHittable(row)
        assertSoon(row.label.contains("Backcountry"), row.label)
        row.tap()
        let park = app.buttons["discipline-park"]
        XCTAssertTrue(park.waitForExistence(timeout: UIWait.appear))
        park.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        assertSoon(row.label.contains("Park"), row.label)
    }

    private func step(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = UIWait.appear) {
        let b = app.buttons[id]
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "'\(id)' should appear")
        b.tap()
    }
}
