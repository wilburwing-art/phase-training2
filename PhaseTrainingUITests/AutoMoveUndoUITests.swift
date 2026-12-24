import XCTest

/// An automatic missed-day move shows its reason on Week and can be undone.
///
/// Seeded via `--seed-missed-move-demo`: a past missed push day in a 3-lift
/// week. The foreground autopilot moves it to the only valid rest day (+2,
/// row 4), so Week shows "Moved from ..." and an Undo button on that row.
final class AutoMoveUndoUITests: XCTestCase {

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--ui-test-onboarded",
            "--ui-test-reset",
            "--seed-missed-move-demo",
            "--seed-ski-primary",
        ]
        app.launch()
        return app
    }

    private func rowLabels(_ app: XCUIApplication) -> String {
        (0..<7).map { app.descendants(matching: .any)["week-day-row-\($0)"].label }
            .joined(separator: " | ")
    }

    func test_autoMove_showsReason_andUndoPutsDayBack() {
        let app = launch()
        let weekTab = app.tabBars.buttons["Week"]
        XCTAssertTrue(weekTab.waitForExistence(timeout: UIWait.appear))
        weekTab.tap()

        let undo = app.buttons["week-undo-move-4"]
        XCTAssertTrue(undo.waitForExistence(timeout: UIWait.appear),
                      "the auto move should offer Undo. Rows: \(rowLabels(app))")
        let moved = app.descendants(matching: .any)["week-day-row-4"]
        assertSoon(moved.label.contains("Moved from"),
                      "row 4 should give the move reason, got: \(moved.label)")

        undo.tap()

        XCTAssertTrue(app.buttons["week-undo-move-4"].waitForNonExistence(timeout: UIWait.appear),
                      "Undo should go once the move is reversed")
        assertSoon(app.descendants(matching: .any)["week-day-row-4"].label.contains(", REST,"),
                      "row 4 should be a rest day again. Rows: \(rowLabels(app))")
        assertSoon(app.descendants(matching: .any)["week-day-row-0"].label.contains(", LIFT,"),
                      "row 0 should hold the lift again. Rows: \(rowLabels(app))")
    }
}
