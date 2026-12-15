import XCTest

/// Program quality 4.1: setting season months in the Seasons sheet swaps the
/// manual chips for a derived row, and clearing brings the chips back.
final class SeasonMonthsUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The phase season months Dec to Mar give today. The seed has no peak
    /// date, so event prep never comes back.
    private func expectedPhase() -> String {
        let cal = Calendar.current
        let now = cal.startOfDay(for: Date())
        let month = cal.component(.month, from: now)
        if month >= 12 || month <= 3 { return "In-season" }
        let year = cal.component(.year, from: now)
        let opener = cal.date(from: DateComponents(year: year, month: 12, day: 1))!
        let days = cal.dateComponents([.day], from: now, to: opener).day ?? 999
        return days <= 56 ? "Pre-season" : "Off-season"
    }

    private func pick(_ app: XCUIApplication, menu id: String, month: String) {
        let menu = app.buttons[id]
        XCTAssertTrue(menu.waitForExistence(timeout: 6), "'\(id)' should appear")
        menu.tap()
        let item = app.buttons[month]
        XCTAssertTrue(item.waitForExistence(timeout: 4), "'\(month)' should be in the menu")
        item.tap()
    }

    func test_setMonths_swapsChipsForDerivedRow_andClearRestores() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-reset", "--ui-test-onboarded", "--seed-ski-primary", "--seed-plan-demo"]
        app.launch()

        let week = app.tabBars.buttons["Week"]
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        week.tap()
        let badge = app.buttons["season-phase-badge-week"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        badge.tap()

        let editMonths = app.buttons["year-calendar-edit-months"]
        XCTAssertTrue(editMonths.waitForExistence(timeout: 6))
        editMonths.tap()

        let eventPrep = app.buttons["season-chip-alpine-skiing-event_prep"]
        XCTAssertTrue(eventPrep.waitForExistence(timeout: 6))
        eventPrep.tap()

        pick(app, menu: "season-months-start-alpine-skiing", month: "December")
        pick(app, menu: "season-months-end-alpine-skiing", month: "March")

        let derived = app.descendants(matching: .any)["season-derived-alpine-skiing"]
        XCTAssertTrue(derived.waitForExistence(timeout: 6), "the derived row replaces the chips")
        XCTAssertFalse(app.buttons["season-chip-alpine-skiing-event_prep"].exists)
        XCTAssertFalse(app.buttons["season-chip-alpine-skiing-off_season"].exists)
        XCTAssertEqual(derived.label, "\(expectedPhase()), from your season months, Dec to Mar")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "season-months-set"
        shot.lifetime = .keepAlways
        add(shot)

        let clear = app.buttons["season-months-clear-alpine-skiing"]
        XCTAssertTrue(clear.waitForExistence(timeout: 4))
        clear.tap()

        let back = app.buttons["season-chip-alpine-skiing-event_prep"]
        XCTAssertTrue(back.waitForExistence(timeout: 6), "the manual chips return")
        XCTAssertFalse(derived.exists)
        XCTAssertTrue(back.isSelected, "the manual Event prep pick is restored")
    }

    func test_weekBadge_opensYearCalendar() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-reset", "--ui-test-onboarded", "--seed-ski-primary", "--seed-plan-demo"]
        app.launch()

        let week = app.tabBars.buttons["Week"]
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        week.tap()
        let badge = app.buttons["season-phase-badge-week"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))

        let headerShot = XCTAttachment(screenshot: app.screenshot())
        headerShot.name = "week-header-badge"
        headerShot.lifetime = .keepAlways
        add(headerShot)

        badge.tap()
        XCTAssertTrue(app.navigationBars["Your year"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.descendants(matching: .any)["year-calendar-card"].waitForExistence(timeout: 6))
        let block = app.buttons["year-calendar-block-0"]
        XCTAssertTrue(block.waitForExistence(timeout: 6))

        let sheetShot = XCTAttachment(screenshot: app.screenshot())
        sheetShot.name = "year-calendar-sheet"
        sheetShot.lifetime = .keepAlways
        add(sheetShot)

        block.tap()
        let size = app.buttons["goal-size"]
        XCTAssertTrue(size.waitForExistence(timeout: 6))
        size.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 4))
        app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.navigationBars["Your year"].waitForExistence(timeout: 4))
        app.buttons["Done"].firstMatch.tap()

        XCTAssertTrue(badge.waitForExistence(timeout: 6))
        XCTAssertTrue(badge.label.contains("Muscle size focus"), "badge label was '\(badge.label)'")
    }
}
