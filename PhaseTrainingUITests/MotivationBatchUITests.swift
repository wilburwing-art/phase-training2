// MotivationBatchUITests.swift — the 2026-10-13 motivation batch, end to end.
//
// Four surfaces changed and none had a UI test: the Today eyebrow now leads
// with the sport and the subtitle counts down to the season opener in pre-
// season; the exercise action sheet shows the running affinity and lets an
// avoid-list entry be undone; Profile gained a Favorite exercises row; the
// Progress strength card reads the change against the user's own best 90
// days back. Screenshots are attached at each stop so a device sweep can
// compare them (`xcrun xcresulttool export attachments`).
//
// The Complete screen's mood line (item 2 of the same batch, built the
// same day) is covered here too: tap a mood, it reads as selected, re-tap
// clears it. Persistence is pinned by SessionStoreTests.

import XCTest

final class MotivationBatchUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_todayEyebrowCountdownAndAffinitySheet() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset",
                                "--seed-plan-demo", "--seed-ski-primary", "--seed-season-countdown"]
        app.launch()

        let today = app.tabBars.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: UIWait.appear))

        // The eyebrow and the subtitle are separate texts on this header, so
        // each is matched by content on its own.
        let eyebrow = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "ALPINE SKIING · PRE-SEASON")).firstMatch
        XCTAssertTrue(eyebrow.waitForExistence(timeout: UIWait.appear), "eyebrow should lead with the sport" + dump(app))
        let countdown = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "season in 34d")).firstMatch
        XCTAssertTrue(countdown.waitForExistence(timeout: UIWait.appear), "subtitle should count down to the opener" + dump(app))
        attach(app, "today-identity-countdown")

        // Recommend more, then reopen: the row carries the running score.
        let row = app.descendants(matching: .any)["today-edit-1"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear), "first Today row should exist" + dump(app))
        app.scrollTodayRowAboveBottomStack(row)
        assertSoon(row.isHittable, "first Today row should clear the Start button" + dump(app))
        row.tap()
        let more = app.buttons["exercise-action-recommend-more"]
        XCTAssertTrue(more.waitForExistence(timeout: UIWait.appear), "action sheet should open" + dump(app))
        assertSoon(!(more.label.contains("+")), "fresh install has no score yet: \(more.label)")
        more.tap()
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        row.tap()
        XCTAssertTrue(more.waitForExistence(timeout: UIWait.appear))
        assertSoon(more.label.contains("+1"), "row should show the score after one tap: \(more.label)")
        attach(app, "action-sheet-affinity")

        // Avoid, then reopen: the row flips to an undo.
        let avoid = app.buttons["exercise-action-avoid"]
        assertSoon(avoid.exists)
        assertSoon(avoid.label.contains("Don't recommend again"), avoid.label)
        avoid.tap()
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        row.tap()
        XCTAssertTrue(avoid.waitForExistence(timeout: UIWait.appear))
        assertSoon(avoid.label.contains("On your avoid-list"), "avoid row should toggle: \(avoid.label)")
        attach(app, "action-sheet-avoided")
        avoid.tap()   // undo, so Profile below shows only the favorite

        // Profile: the favorite is listed, and the editor lists the chip.
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: UIWait.appear))
        profile.tap()
        let favRow = app.staticTexts["Favorite exercises"]
        XCTAssertTrue(scrollTo(favRow, in: app), "Profile should list Favorite exercises" + dump(app))
        assertSoon(app.staticTexts["Bench Press"].exists, "row value should name the one favorite" + dump(app))
        favRow.tap()
        XCTAssertTrue(app.navigationBars["Favorite exercises"].waitForExistence(timeout: UIWait.appear), "editor should open" + dump(app))
        assertSoon(app.staticTexts["Bench Press"].exists)
        assertSoon(app.staticTexts["+1"].exists, "chip should carry the score")
        attach(app, "profile-favorites")
    }

    func test_progressStrengthRowShowsSelfDelta() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-progress-demo"]
        app.launch()
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: UIWait.appear))
        progress.tap()

        XCTAssertTrue(scrollTo(app.staticTexts["STRENGTH RATIOS"], in: app), "strength card should render" + dump(app))
        let delta = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "in 90d · est 1RM")).firstMatch
        XCTAssertTrue(delta.waitForExistence(timeout: UIWait.appear),
                      "a lift with a session past the 90-day window should read its change first" + dump(app))
        assertSoon(delta.label.hasPrefix("+"), "the seed progresses, so the change is positive: \(delta.label)")
        attach(app, "progress-strength-delta")

        // The PR feed sits above the strength card, so it is already passed.
        XCTAssertTrue(app.staticTexts["RECENT PRs"].exists)
        XCTAssertTrue(scrollTo(app.staticTexts["BODY WEIGHT"], in: app))
        attach(app, "progress-body-after-prs")
    }

    func test_completeScreenMoodChipTogglesAndSticks() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-supersets-demo"]
        app.launch()

        // Same route KettleCompleteUITests takes: seeded log -> Finish ->
        // confirm (sets are still open) -> Complete.
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))
        app.buttons["log-finish"].tap()
        let finishConfirm = app.alerts.buttons["Finish"]
        XCTAssertTrue(finishConfirm.waitForExistence(timeout: UIWait.appear))
        finishConfirm.tap()
        XCTAssertTrue(app.buttons["complete-done"].waitForExistence(timeout: UIWait.appear))

        let better = app.buttons["mood-better"]
        XCTAssertTrue(scrollTo(better, in: app), "the mood line should sit under the note")
        assertSoon(app.staticTexts["Mood after?"].exists)
        assertSoon(!better.isSelected)
        better.tap()
        assertSoon(better.isSelected, "tapping a mood should select it")
        assertSoon(!app.buttons["mood-same"].isSelected, "moods are mutually exclusive")
        Thread.sleep(forTimeInterval: 0.5)   // let the press highlight fade before the frame
        attach(app, "mood-better")

        // Switching moves the selection; re-tap clears.
        app.buttons["mood-same"].tap()
        assertSoon(app.buttons["mood-same"].isSelected)
        assertSoon(!better.isSelected)
        app.buttons["mood-same"].tap()
        assertSoon(!app.buttons["mood-same"].isSelected, "re-tap should clear the mood")

        app.buttons["complete-done"].tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: UIWait.appear))
    }

    // MARK: - Helpers

    /// Swipe until the element is on screen (hittable), not merely in the
    /// hierarchy, so the attached screenshot shows the card being asserted.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, maxDrags: Int = 30) -> Bool {
        var drags = 0
        while !(element.exists && element.isHittable) && drags < maxDrags {
            app.dragUp()
            drags += 1
        }
        return element.waitForExistence(timeout: UIWait.appear)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func dump(_ app: XCUIApplication) -> String {
        "\n--- elements ---\n" + app.debugDescription.split(separator: "\n").prefix(80).joined(separator: "\n")
    }
}
