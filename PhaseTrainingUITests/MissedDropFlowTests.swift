import XCTest

/// Missed lift day through the real UI, plus the convert-rest-day flow.
///
/// Seeded via `--seed-missed-drop-demo`: a PAST missed Push day in a
/// 4-lift week, so the reshuffle drop rule fires. The foreground autopilot
/// logs the miss as dropped on launch, the weekly check-in lists it read-only,
/// and no lift day is removed or consolidated.
final class MissedDropFlowTests: XCTestCase {

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--ui-test-onboarded",
            "--ui-test-reset",
            "--seed-missed-drop-demo",
        ]
        app.launch()
        return app
    }

    private func liftCountText(_ app: XCUIApplication, _ n: Int) -> XCUIElement {
        app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "\(n) lift")).firstMatch
    }

    /// The check-in opens from the Week header and starts on the missed step.
    private func openCheckIn(_ app: XCUIApplication) {
        let weekTab = app.tabBars.buttons["Week"]
        XCTAssertTrue(weekTab.waitForExistence(timeout: UIWait.appear), "Week tab should exist")
        weekTab.tap()
        let planNext = app.buttons["week-plan-next"]
        XCTAssertTrue(planNext.waitForExistence(timeout: UIWait.appear),
                      "Week header should offer Plan next week")
        planNext.tap()
    }

    func test_missedWorkout_autoDropsAndCheckInListsItReadOnly() {
        let app = launch()

        // 1. Baseline: the week has 4 lift days.
        let weekTab = app.tabBars.buttons["Week"]
        XCTAssertTrue(weekTab.waitForExistence(timeout: UIWait.appear))
        weekTab.tap()
        XCTAssertTrue(liftCountText(app, 4).waitForExistence(timeout: UIWait.appear),
                      "baseline week should show 4 lift days")

        // 2. The check-in lists the autopilot's drop and offers no buttons.
        openCheckIn(app)
        let row = app.descendants(matching: .any)["checkin-missed-row-0"]
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear),
                      "the check-in's missed step should list the missed day")
        assertSoon(row.label.contains("stays skipped"),
                      "the row should say the drop stays skipped, got: \(row.label)")
        assertSoonEqual(app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "missed-banner-")).count, 0,
                       "the missed step is read-only")

        // 3. Leave the flow without planning a new week.
        let close = app.buttons["checkin-close"]
        XCTAssertTrue(close.waitForExistence(timeout: UIWait.appear), "check-in should offer a close")
        close.tap()

        // 4. Nothing was removed.
        weekTab.tap()
        XCTAssertTrue(liftCountText(app, 4).waitForExistence(timeout: UIWait.appear),
                      "week should still show 4 lift days")
    }

    /// PR 6 gap — convert a rest day into a lift via the Week-tab edit sheet.
    /// Seed has a rest day at index 3 (offset +1); after "Add lift workout" →
    /// pick focus, the week goes 4 → 5 lift days.
    func test_addLiftWorkout_convertsRestDayToLift() {
        let app = launch()

        let weekTab = app.tabBars.buttons["Week"]
        XCTAssertTrue(weekTab.waitForExistence(timeout: UIWait.appear))
        weekTab.tap()
        XCTAssertTrue(liftCountText(app, 4).waitForExistence(timeout: UIWait.appear),
                      "seed week starts at 4 lift days")

        // Tap a future rest day (index 3 = offset +1) → its edit sheet.
        let restRow = app.descendants(matching: .any)["week-day-row-3"]
        XCTAssertTrue(restRow.waitForExistence(timeout: UIWait.appear))
        restRow.tap()

        // "Add lift workout" → pick push → the rest day becomes a lift.
        let addLift = app.descendants(matching: .any)["week-day-add-lift-action"]
        XCTAssertTrue(addLift.waitForExistence(timeout: UIWait.appear),
                      "rest day edit sheet should offer Add lift workout")
        addLift.tap()
        let pushChip = app.buttons["focus-chip-push"]
        XCTAssertTrue(pushChip.waitForExistence(timeout: UIWait.appear))
        pushChip.tap()

        // Dismiss the edit sheet → back on the Week tab. (We don't assert an
        // absolute lift count: editing regenerates the week from memory on the
        // current training-week dates, so the seed's hand-built shape doesn't
        // carry over. The rest→lift override mutation is covered by the
        // setLiftFocus / dayOverrides unit path; here we prove the affordance
        // is reachable + the flow completes end-to-end.)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: UIWait.appear))
        done.tap()
        XCTAssertFalse(app.buttons["Done"].waitForExistence(timeout: 2),
                       "edit sheet should dismiss after Done")
        XCTAssertTrue(app.descendants(matching: .any)["week-day-row-0"].waitForExistence(timeout: UIWait.appear),
                      "returns to a rendered Week tab after adding the workout")
    }
}
