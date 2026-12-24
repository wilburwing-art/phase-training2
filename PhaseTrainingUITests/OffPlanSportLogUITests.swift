// OffPlanSportLogUITests.swift — log a sport session on a day the plan
// did not schedule one. Record only: the planned day stays as it was.

import XCTest

final class OffPlanSportLogUITests: XCTestCase {

    func test_restDay_logSportDay_flipsRowToEdit() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-rest-day-demo"]
        app.launch()

        let row = app.buttons["today-log-sport-off-plan"]
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear), "a rest day should offer the off-plan sport log row")
        app.scrollUntilHittable(row)
        assertSoonEqual(row.label, "Log a sport day")
        assertSoon(row.isHittable && row.isEnabled)
        row.tap()

        let save = app.buttons["sport-log-save"]
        XCTAssertTrue(save.waitForExistence(timeout: UIWait.appear), "the log sheet should open")
        assertSoon(save.isHittable && save.isEnabled)
        save.tap()

        let edit = app.buttons["today-log-sport-off-plan"]
        XCTAssertTrue(edit.waitForExistence(timeout: UIWait.appear))
        let predicate = NSPredicate(format: "label == %@", "Edit today's sport log")
        expectation(for: predicate, evaluatedWith: edit)
        waitForExpectations(timeout: UIWait.appear)
    }
}
