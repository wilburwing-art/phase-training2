// BeliefScreenUITests.swift — the "What I believe about you" page, end to end.
//
// BeliefScreenModelTests cover the math behind the page, not whether each
// section is on screen or whether the Progress row reaches it. Three shapes:
//   - populated (--seed-progress-demo + --seed-belief-demo): form, recovery,
//     adherence, a lift trend, a test-week scorecard row and the correction
//     button all render
//   - empty (--seed-body-only-demo, no sessions): the FORM and SCORECARD empty lines show
//   - Pro required (--ui-test-require-pro): the row opens the paywall and the
//     page stays closed
//
// Progress shows the belief row only when the user has sessions or other data,
// so the two non-populated tests seed body logs to reach it.

import XCTest

final class BeliefScreenUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_beliefPage_rendersEachSection() throws {
        let app = launch(extra: ["--seed-progress-demo", "--seed-belief-demo"])
        openBeliefPage(in: app)

        for id in ["belief-form-strength", "belief-recovery"] {
            XCTAssertTrue(scrollTo(any(app, id), in: app), "\(id) should render" + dump(app))
        }

        let kept = app.staticTexts["6 of 6 planned days kept"]
        XCTAssertTrue(scrollTo(kept, in: app), "adherence headline missing" + dump(app))
        let weekday = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'belief-weekday-'")).firstMatch
        XCTAssertTrue(scrollTo(weekday, in: app), "no belief-weekday-* row" + dump(app))

        XCTAssertTrue(scrollTo(any(app, "belief-lift-bench"), in: app),
                      "belief-lift-bench should render" + dump(app))

        let test = any(app, "belief-scorecard-test-bench")
        XCTAssertTrue(scrollTo(test, in: app), "bench scorecard row missing" + dump(app))
        XCTAssertTrue(test.label.contains("Tested"),
                      "scorecard row label should say Tested, got '\(test.label)'" + dump(app))

        XCTAssertTrue(scrollTo(any(app, "belief-add-correction"), in: app),
                      "belief-add-correction should render" + dump(app))
    }

    func test_beliefPage_emptyState() throws {
        let app = launch(extra: ["--seed-body-only-demo"])
        openBeliefPage(in: app)

        let form = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No logged training yet'")).firstMatch
        XCTAssertTrue(scrollTo(form, in: app), "FORM empty line missing" + dump(app))
        let scorecard = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No test weeks yet'")).firstMatch
        XCTAssertTrue(scrollTo(scorecard, in: app), "SCORECARD empty line missing" + dump(app))
    }

    func test_beliefRow_paywallWhenProRequired() throws {
        let app = launch(extra: ["--seed-body-only-demo", "--ui-test-require-pro"])
        let row = openRow(in: app)
        XCTAssertTrue(row.label.contains("Pro"), "locked row should say Pro, got '\(row.label)'")
        row.tap()

        let paywall = ["paywall-restore", "paywall-unconfigured", "paywall-terms"].map { any(app, $0) }
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !paywall.contains(where: { $0.exists }) {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(paywall.contains(where: { $0.exists }), "paywall should open" + dump(app))
        XCTAssertFalse(any(app, "belief-screen").exists, "the page must stay closed behind the paywall")
    }

    // MARK: - Helpers

    private func launch(extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset"] + extra
        app.launch()
        return app
    }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    @discardableResult
    private func openRow(in app: XCUIApplication) -> XCUIElement {
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 10), "Progress tab should exist")
        progress.tap()
        let row = any(app, "progress-belief-row")
        XCTAssertTrue(scrollTo(row, in: app), "belief row should render" + dump(app))
        // The stack is not lazy, so the row exists long before it is on screen.
        var swipes = 0
        while !row.isHittable && swipes < 14 {
            app.swipeUp()
            swipes += 1
        }
        return row
    }

    private func openBeliefPage(in app: XCUIApplication) {
        let row = openRow(in: app)
        XCTAssertTrue(row.isHittable && row.isEnabled, "belief row not tappable" + dump(app))
        row.tap()
        XCTAssertTrue(any(app, "belief-screen").waitForExistence(timeout: 8),
                      "belief page should open" + dump(app))
    }

    @discardableResult
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 14) -> Bool {
        var swipes = 0
        while !element.exists && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
        return element.waitForExistence(timeout: 3)
    }

    private func dump(_ app: XCUIApplication) -> String {
        let els = app.descendants(matching: .any).allElementsBoundByIndex
            .prefix(80)
            .map { "\($0.identifier)|\($0.label)" }
            .filter { $0 != "|" }
            .joined(separator: ", ")
        return "; visible: " + els
    }
}
