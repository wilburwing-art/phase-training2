// ProgressUITestCase.swift: launch and scroll helpers shared by the two
// Progress tab suites, ProgressScreenUITests and ProgressLargeTextUITests.
// It holds no test cases.

import XCTest

class ProgressUITestCase: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func launch(seed: String?, textSize: String? = nil,
                extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset"]
        if let seed { app.launchArguments.append(seed) }
        app.launchArguments += extra
        if let textSize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize]
        }
        app.launch()
        return app
    }

    func openProgress(in app: XCUIApplication) {
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear), "Progress tab should exist")
        progress.tap()
    }

    /// Bring `element` near the top, so its card fills the screen. Swipes
    /// cover the distance while it is off screen. Then each drag is slow and
    /// ends in a hold: a fast one carries the title off the top.
    func bringToTop(_ element: XCUIElement, in app: XCUIApplication) {
        var moves = 0
        var top = element.frame.minY
        while top > 220 && moves < 30 {
            if top > 5000 {
                // About 4,200 pt.
                app.swipeUp(velocity: XCUIGestureVelocity(rawValue: 8000))
            } else if top > 1200 {
                // About 800 pt.
                app.swipeUp(velocity: .fast)
            } else {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
                let distance = min(top - 150, 400)
                from.press(forDuration: 0.05,
                           thenDragTo: from.withOffset(CGVector(dx: 0, dy: -distance)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            moves += 1
            let moved = element.frame.minY
            // The last card stops short of the top at the end of the page.
            if abs(moved - top) < 1 { break }
            top = moved
        }
    }

    func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Per the repo's XCUITest recipe: put the element dump in the failure
    /// message so a missing-vs-renamed element is diagnosed in one run.
    func elementDump(_ app: XCUIApplication) -> String {
        let texts = app.staticTexts.allElementsBoundByIndex
            .prefix(40)
            .map { "\($0.identifier)|\($0.label)" }
            .joined(separator: ", ")
        return "; visible text: " + texts
    }
}
