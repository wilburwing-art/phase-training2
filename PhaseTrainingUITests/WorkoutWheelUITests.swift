// WorkoutWheelUITests.swift — Today's card pager is the workout switcher.
//
// Asserts on the EXERCISE LIST rather than on the title, because a title that
// changes proves only that a label moved. The list changing proves the
// override actually reached PlanStore, regenerated the plan, and re-composed
// the day's workout — the whole path.

import XCTest

final class WorkoutWheelUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--ui-test-onboarded", "--ui-test-reset",
            "--seed-plan-demo",        // 5-exercise planned push day
            "--seed-saved-workouts",   // 3 saved routines to switch to
        ]
        app.launch()
        return app
    }

    /// A BUTTON, not an otherElement: the wheel carries an adjustable action
    /// plus a default action, so XCUITest types it as interactive.
    private func wheel(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["today-workout-wheel"]
    }

    /// Swipes left until `name` shows in today's list. Returns the swipe
    /// count, or nil when `maxSwipes` ran out first. Showcase stops that do not
    /// resolve for a profile are skipped, so the saved stops' offset varies.
    private func swipeLeft(_ w: XCUIElement, until name: String, in app: XCUIApplication,
                           maxSwipes: Int = 6) -> Int? {
        for n in 1...maxSwipes {
            let before = w.value as? String
            w.swipeLeft()
            // The plan lists an Overhead Press too, so a look before the swipe
            // lands counts the plan as the saved stop (run 51549741398).
            assertSoon(w.value as? String != before, "swipe \(n) should change the stop")
            if app.staticTexts[name].waitForExistence(timeout: 3) { return n }
        }
        return nil
    }

    func testSwipingTheTitleSwitchesTodaysWorkout() {
        let app = launch()

        // Planned: the seeded push day, 5 exercises.
        XCTAssertTrue(app.staticTexts["Bench Press"].waitForExistence(timeout: UIWait.appear),
                      "planned workout should be showing")
        assertSoon(app.staticTexts["Lateral Raise"].exists,
                      "planned workout has a 4th exercise")
        assertSoon(app.staticTexts["Tricep Pushdown"].exists,
                      "planned workout has a 5th exercise")

        // Swipe past the showcase stops to the first saved workout
        // ("Quick Push", 3 lifts). Order: planned, showcase, saved, samples.
        let w = wheel(app)
        XCTAssertTrue(w.waitForExistence(timeout: UIWait.appear), "the card pager should exist")
        guard let swipes = swipeLeft(w, until: "Overhead Press", in: app) else {
            return XCTFail("no stop within 6 swipes showed the saved routine's Overhead Press")
        }
        XCTAssertGreaterThan(swipes, 1, "showcase stops should sit between planned and saved")

        // The override took effect: the 4th exercise is gone.
        let laterals = app.staticTexts["Lateral Raise"]
        assertSoon(!laterals.exists,
                       "the planned workout's 4th exercise should be gone after switching")

        // Swipe back to the planned session: the override clears and the
        // original workout returns.
        for _ in 0..<swipes {
            let before = w.value as? String
            w.swipeRight()
            assertSoon(w.value as? String != before, "a swipe back should change the stop")
        }
        XCTAssertTrue(app.staticTexts["Lateral Raise"].waitForExistence(timeout: UIWait.appear),
                      "swiping back to the planned stop should restore the plan exactly")
        assertSoon(app.staticTexts["Tricep Pushdown"].exists,
                      "the whole planned workout should be back, not a re-derived one")
    }

    /// Showcase stops exist for every user, so the wheel renders with no
    /// saved workouts at all.
    func testFreshUserSeesShowcaseStops() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-plan-demo"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Bench Press"].waitForExistence(timeout: UIWait.appear))
        XCTAssertTrue(wheel(app).waitForExistence(timeout: UIWait.appear),
                      "showcase stops give a user with no saved workouts a wheel")
    }

    /// One swipe from the planned stop lands on Upper Body Strength (573),
    /// and swiping back restores the planned day.
    func testSwipingToShowcaseSwapsTodaysList() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-plan-demo"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Bench Press"].waitForExistence(timeout: UIWait.appear))
        let w = wheel(app)
        XCTAssertTrue(w.waitForExistence(timeout: UIWait.appear))
        w.swipeLeft()
        XCTAssertTrue(app.staticTexts["Barbell Bench Press"].waitForExistence(timeout: UIWait.appear),
                      "the first showcase stop should put Upper Body Strength in today's list")
        assertSoon(!app.staticTexts["Tricep Pushdown"].exists,
                       "the planned day's exercises should be gone after switching")

        w.swipeRight()
        XCTAssertTrue(app.staticTexts["Tricep Pushdown"].waitForExistence(timeout: UIWait.appear),
                      "swiping back should restore the planned day")
        assertSoon(app.staticTexts["Bench Press"].exists)
    }
}
