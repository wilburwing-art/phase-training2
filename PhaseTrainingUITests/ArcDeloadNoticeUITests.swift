import XCTest

/// After three build weeks the week is lighter, labelled DELOAD on Today and
/// noted on the Week tab with a "Train normally" button that declines it.
final class ArcDeloadNoticeUITests: XCTestCase {

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--ui-test-onboarded",
            "--ui-test-reset",
            "--seed-plan-demo",
            "--seed-arc-deload",
        ]
        app.launch()
        return app
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        add(shot)
    }

    private func deloadLabels(_ app: XCUIApplication) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "DELOAD"))
    }

    func test_weekNotice_showsAndDeclineRemovesIt() {
        let app = launch()

        XCTAssertTrue(deloadLabels(app).firstMatch.waitForExistence(timeout: UIWait.appear),
                      "Today eyebrow should end in DELOAD")

        let weekTab = app.tabBars.buttons["Week"]
        XCTAssertTrue(weekTab.waitForExistence(timeout: UIWait.appear))
        weekTab.tap()

        let notice = app.staticTexts["arc-deload-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: UIWait.appear), "arc deload notice should show on Week")
        assertSoonEqual(notice.label, "Three hard weeks in a row, so this week is lighter")
        let decline = app.buttons["arc-deload-decline"]
        assertSoon(decline.exists)
        assertSoon(decline.isHittable)
        assertSoon(!app.buttons["arc-deload-test-week"].exists,
                       "no test-week button without the opt-in")

        for idx in 0..<7 {
            let row = app.descendants(matching: .any)["week-day-row-\(idx)"]
            XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear), "week-day-row-\(idx) missing")
            assertSoon(row.isHittable, "week-day-row-\(idx) not hittable with the notice showing")
        }
        attachScreenshot("week-arc-deload")

        decline.tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: UIWait.appear), "declining should remove the notice")
        attachScreenshot("week-after-decline")

        app.tabBars.buttons["Today"].tap()
        assertSoon(app.tabBars.buttons["Today"].isSelected)
        assertSoonEqual(deloadLabels(app).count, 0, "Today should no longer read DELOAD")
    }

    func test_optIn_offersTestWeekAndSwitches() {
        let app = launch()

        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: UIWait.appear))
        profileTab.tap()
        let toggle = app.switches["profile-test-weeks-toggle"]
        app.scrollUntilHittable(toggle)
        assertSoon(toggle.exists, "profile-test-weeks-toggle missing")
        toggle.tap()
        assertSoonEqual(toggle.value as? String, "1", "the tap should turn Test weeks on")
        attachScreenshot("profile-test-weeks-on")

        app.tabBars.buttons["Week"].tap()
        let notice = app.staticTexts["arc-deload-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(notice.label, "Three hard weeks in a row, so this week is lighter")
        let testWeek = app.buttons["arc-deload-test-week"]
        XCTAssertTrue(testWeek.waitForExistence(timeout: UIWait.appear), "test week button should show when opted in")
        assertSoon(testWeek.isHittable)
        assertSoon(app.buttons["arc-deload-decline"].isHittable)
        attachScreenshot("week-opted-in-light")

        testWeek.tap()
        let lightWeek = app.buttons["arc-deload-light-week"]
        XCTAssertTrue(lightWeek.waitForExistence(timeout: UIWait.appear), "light week button should replace test week")
        assertSoonEqual(app.staticTexts["arc-deload-notice"].label,
                       "Three hard weeks in a row, so this week tests your main lifts")
        attachScreenshot("week-test-week")

        lightWeek.tap()
        XCTAssertTrue(app.buttons["arc-deload-test-week"].waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(app.staticTexts["arc-deload-notice"].label,
                       "Three hard weeks in a row, so this week is lighter")
        attachScreenshot("week-back-to-light")
    }
}
