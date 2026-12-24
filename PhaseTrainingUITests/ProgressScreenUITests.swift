// ProgressScreenUITests.swift — the Progress tab's card stack, end to end.
//
// No UI test reached this tab except SorenessReachabilityUITests, which
// asserts one pill. Every other card could stop rendering and nothing would
// fail: the unit suites cover the math behind the cards, not whether the
// cards are on screen.
//
// Two shapes matter and are separate view trees, so passing in one says
// nothing about the other:
//   - populated (--seed-progress-demo): the full stack
//   - body-data-only (--seed-body-only-demo): Progress gates PER CARD, so a
//     user who has logged weight but no workout must still see their data.
//     The whole screen used to collapse to "Nothing yet." here.
//
// Card titles are asserted as literal strings. `.styled(.micro)` applies no
// text-case transform, so what the source writes is what XCUITest reads, and
// these assertions double as a copy guard.
//
// The cards at accessibility text sizes are in ProgressLargeTextUITests.

import XCTest

final class ProgressScreenUITests: ProgressUITestCase {

    // MARK: - Populated

    func test_progressTab_rendersCardStack() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        // Above the fold.
        XCTAssertTrue(app.staticTexts["WEEK"].waitForExistence(timeout: UIWait.appear),
                      "stat strip should render" + elementDump(app))
        assertSoon(app.staticTexts["TOTAL"].exists)

        // Each card, scrolling as we go. Order matches ProgressScreen.content.
        for title in [
            "TRAINING DAYS",
            "SESSIONS / WEEK",
            "VOLUME / WEEK",
            "TOP EXERCISES",
            "RECENT PRs",
            "STRENGTH RATIOS",
            "MUSCLE BALANCE · 4w",
            "BODY WEIGHT",
            "BODY COMPOSITION",
            "RECOVERY",
            "RECENT SESSIONS",
            "RECENT FEEDBACK",
        ] {
            XCTAssertTrue(scrollTo(app.staticTexts[title], in: app),
                          "\(title) card should render on a populated Progress tab")
        }

        // The mood-after line under SESSIONS / WEEK. The seed rates six of
        // seven sessions, five of them "better".
        XCTAssertTrue(scrollTo(app.staticTexts["5 of your last 6 left you feeling better"], in: app),
                      "SESSIONS / WEEK should reflect the seeded mood-after tally")
    }

    /// Gap 2026-12 3.1: the cards sit under five fixed headers, in order.
    /// The content stack is a plain VStack, so every header exists before
    /// any scroll and all five frames come from one scroll offset.
    func test_progressTab_groupHeadersInFixedOrder() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let groups = [("this-week", "This week"), ("strength", "Strength"),
                      ("body", "Body"), ("recovery", "Recovery"),
                      ("history", "History")]
        let headers = groups.map { app.staticTexts["progress-group-\($0.0)"] }
        XCTAssertTrue(headers[0].waitForExistence(timeout: UIWait.appear),
                      "This week header should render" + elementDump(app))
        var lastY = -CGFloat.greatestFiniteMagnitude
        for (header, group) in zip(headers, groups) {
            assertSoon(header.exists, "\(group.1) header should render" + elementDump(app))
            assertSoonEqual(header.label, group.1)
            XCTAssertGreaterThan(header.frame.minY, lastY,
                                 "\(group.1) should sit below the group before it")
            lastY = header.frame.minY
        }
    }

    /// Program quality 4.2: "Your year" is the first card, above the "This
    /// week" header, and its button opens the Seasons sheet.
    func test_progressTab_yearCalendarCardLeadsAndOpensSeasons() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let card = app.descendants(matching: .any)["year-calendar-card"]
        XCTAssertTrue(card.waitForExistence(timeout: UIWait.appear),
                      "the year calendar card should render" + elementDump(app))
        let block = app.descendants(matching: .any)["year-calendar-block-0"]
        assertSoon(block.exists, "the card should list its first block" + elementDump(app))
        let thisWeek = app.staticTexts["progress-group-this-week"]
        assertSoon(thisWeek.exists)
        XCTAssertLessThan(block.frame.minY, thisWeek.frame.minY,
                          "the year sits above the This week group")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "year-calendar-no-sport"
        shot.lifetime = .keepAlways
        add(shot)

        let edit = app.buttons["year-calendar-edit-months"]
        assertSoon(edit.exists, "the card should offer the Seasons editor")
        assertSoonEqual(edit.label, "Set your season phase", "the seed has no primary sport")
        edit.tap()
        XCTAssertTrue(app.navigationBars["Seasons"].waitForExistence(timeout: UIWait.appear),
                      "the button should open the Seasons sheet" + elementDump(app))
    }

    /// Program quality 4.3: a block row on the year card opens the phase
    /// sheet, a focus pick there lands on the row after Done.
    func test_progressTab_yearCalendarBlockOpensPhaseSheetAndPicksFocus() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset",
                                "--seed-progress-demo", "--seed-ski-primary"]
        app.launch()
        openProgress(in: app)

        let edit = app.buttons["year-calendar-edit-months"]
        XCTAssertTrue(edit.waitForExistence(timeout: UIWait.appear), "the card should offer the Seasons editor")
        edit.tap()
        pickMonth(app, menu: "season-months-start-alpine-skiing", month: "December")
        pickMonth(app, menu: "season-months-end-alpine-skiing", month: "March")
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: UIWait.appear), "the Seasons sheet should have Done")
        done.tap()

        let offSeason = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Off-season'")).firstMatch
        XCTAssertTrue(scrollToTap(offSeason, in: app), "an Off-season row should list" + elementDump(app))
        offSeason.tap()

        let size = app.buttons["goal-size"]
        XCTAssertTrue(size.waitForExistence(timeout: UIWait.appear), "the phase sheet should offer Muscle size" + elementDump(app))
        assertSoon(app.staticTexts["WHAT IT BUILDS"].exists)
        size.tap()
        let open = XCTAttachment(screenshot: app.screenshot())
        open.name = "phase-sheet-open"
        open.lifetime = .keepAlways
        add(open)

        app.buttons["Done"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Off-season'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        assertSoon(row.label.contains("Muscle size focus"), "row label was: \(row.label)")
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "year-calendar-after-pick"
        after.lifetime = .keepAlways
        add(after)
    }

    /// Program quality 4.9: a manual Event prep pick in the card's Seasons
    /// sheet re-renders the card under the sheet. The month menus must still
    /// open after it.
    func test_progressTab_monthMenusOpenAfterEventPrepPick() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset",
                                "--seed-progress-demo", "--seed-ski-primary"]
        app.launch()
        openProgress(in: app)

        let edit = app.buttons["year-calendar-edit-months"]
        XCTAssertTrue(edit.waitForExistence(timeout: UIWait.appear), "the card should offer the Seasons editor")
        edit.tap()
        let eventPrep = app.buttons["season-chip-alpine-skiing-event_prep"]
        XCTAssertTrue(eventPrep.waitForExistence(timeout: UIWait.appear), "the Event prep chip should show" + elementDump(app))
        eventPrep.tap()
        assertSoon(eventPrep.isSelected, "the Event prep pick should land")

        pickMonth(app, menu: "season-months-start-alpine-skiing", month: "December")
        pickMonth(app, menu: "season-months-end-alpine-skiing", month: "March")
        let derived = app.descendants(matching: .any)["season-derived-alpine-skiing"]
        XCTAssertTrue(derived.waitForExistence(timeout: UIWait.appear),
                      "both months should land and replace the chips" + elementDump(app))
    }

    private func pickMonth(_ app: XCUIApplication, menu id: String, month: String) {
        let menu = app.buttons[id]
        XCTAssertTrue(menu.waitForExistence(timeout: UIWait.appear), "'\(id)' should appear")
        menu.tap()
        let item = app.buttons[month]
        XCTAssertTrue(item.waitForExistence(timeout: UIWait.appear), "'\(month)' should be in the menu")
        item.tap()
    }

    func test_progressTab_volumeCardShowsVolumeNotSetsWhenWeightsLogged() throws {
        // The card swaps its title AND its series when no weights exist. The
        // seed logs weights, so it must be the volume form.
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        XCTAssertTrue(scrollTo(app.staticTexts["VOLUME / WEEK"], in: app))
        assertSoon(!(app.staticTexts["SETS / WEEK"].exists),
                       "Weighted sets were logged, so the fallback series must not be used")
    }

    /// The heatmap sits at the top and a shaded day opens its session. The
    /// seed logs sessions 1 and 4 days back, so on the 1st through the 4th
    /// of a month they can all fall in the previous month; page back then.
    func test_heatmap_tapDayOpensSession() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        XCTAssertTrue(app.staticTexts["TRAINING DAYS"].waitForExistence(timeout: UIWait.appear),
                      "heatmap card should render" + elementDump(app))
        assertSoon(!app.buttons["progress-heatmap-next"].isEnabled,
                       "cannot page past the current month")
        add(XCTAttachment(screenshot: app.screenshot()))

        let trainedDays = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'progress-heatmap-day-' AND isEnabled == true"))
        if trainedDays.count == 0 {
            app.buttons["progress-heatmap-prev"].tap()
        }
        XCTAssertGreaterThan(trainedDays.count, 0,
                             "a seeded session day should be tappable" + elementDump(app))

        trainedDays.element(boundBy: trainedDays.count - 1).tap()
        XCTAssertTrue(app.navigationBars["Edit session"].waitForExistence(timeout: UIWait.appear),
                      "tapping a trained day should open its session" + elementDump(app))
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    func test_seeAllSessions_opensHistory() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let seeAll = app.buttons["progress-see-all-sessions"]
        XCTAssertTrue(scrollToTap(seeAll, in: app),
                      "See all sessions should be reachable" + elementDump(app))
        seeAll.tap()

        // Assert on the sheet's own content rather than the button vanishing.
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UIWait.appear),
                      "See all sessions should present HistoryScreen" + elementDump(app))
    }

    /// History from the header, without scrolling past the card stack.
    func test_headerHistory_opensHistoryWithoutScrolling() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let history = app.buttons["progress-header-history"]
        XCTAssertTrue(history.waitForExistence(timeout: UIWait.appear),
                      "header History should show on first paint" + elementDump(app))
        assertSoon(history.isHittable, "header History should be on screen")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "progress-header-history"
        shot.lifetime = .keepAlways
        add(shot)
        history.tap()

        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UIWait.appear),
                      "header History should present HistoryScreen" + elementDump(app))
    }

    /// Program quality 4.7: at the largest text size the History button has
    /// its own row, clear of the PROGRESS eyebrow.
    func test_headerHistory_clearsTheEyebrowAtTheLargestTextSize() throws {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategoryAccessibilityXXXL")
        openProgress(in: app)

        let eyebrow = app.staticTexts["PROGRESS"]
        let history = app.buttons["progress-header-history"]
        XCTAssertTrue(eyebrow.waitForExistence(timeout: UIWait.appear),
                      "the header should render" + elementDump(app))
        assertSoon(history.exists, "header History should render" + elementDump(app))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "progress-header-largest-text"
        shot.lifetime = .keepAlways
        add(shot)

        // About 13 pt tall at the default size: a small frame here means the
        // launch argument was ignored and the check below proves nothing.
        XCTAssertGreaterThan(eyebrow.frame.height, 24, "the text size should apply")
        XCTAssertFalse(eyebrow.frame.intersects(history.frame),
                       "PROGRESS \(eyebrow.frame) and HISTORY \(history.frame) should not overlap")
        assertSoon(history.isHittable, "header History should be on screen")
    }

    /// History search narrows the list, a session saves to the Library once,
    /// and Repeat lands in Log with the session's exercises.
    func test_history_searchSaveAsRoutineAndRepeat() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let seeAll = app.buttons["progress-see-all-sessions"]
        XCTAssertTrue(scrollToTap(seeAll, in: app), "See all sessions should be reachable")
        seeAll.tap()

        let search = app.textFields["history-search"]
        XCTAssertTrue(search.waitForExistence(timeout: UIWait.appear),
                      "History should show a search field" + elementDump(app))
        assertSoon(app.staticTexts["7 SESSIONS"].exists, "seed has seven sessions")

        search.tapAndType("zzzz")
        XCTAssertTrue(app.staticTexts["NO MATCHES"].waitForExistence(timeout: UIWait.appear),
                      "a query matching nothing should say so" + elementDump(app))
        assertSoon(app.staticTexts["0 SESSIONS"].exists)
        add(XCTAttachment(screenshot: app.screenshot()))

        app.buttons["history-clear-filters"].tap()
        search.tapAndType("squat\n")
        XCTAssertTrue(app.staticTexts["7 SESSIONS"].waitForExistence(timeout: UIWait.appear),
                      "every seeded session has a squat" + elementDump(app))

        let toggles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'history-toggle-'"))
        XCTAssertGreaterThan(toggles.count, 0)
        toggles.element(boundBy: 0).tap()

        let save = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-save-routine-'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: UIWait.appear),
                      "an expanded session should offer Save as routine" + elementDump(app))
        add(XCTAttachment(screenshot: app.screenshot()))
        save.tap()
        // The button carries its own accessibility label, so the visible
        // "Saved to Library" title is read through `label`.
        let saved = NSPredicate(format: "label CONTAINS 'saved to Library' AND isEnabled == false")
        expectation(for: saved, evaluatedWith: save)
        waitForExpectations(timeout: UIWait.appear)
        add(XCTAttachment(screenshot: app.screenshot()))

        app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-repeat-'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear),
                      "Repeat should open Log" + elementDump(app))
        XCTAssertTrue(app.staticTexts["log-exercise-name-0"].waitForExistence(timeout: UIWait.appear))
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    func test_bodyWeightCard_opensItsLogSheet() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let card = app.buttons["progress-body-weight-card"]
        XCTAssertTrue(scrollToTap(card, in: app), "body weight card should be reachable")
        card.tap()
        // Assert on the sheet's own content rather than the `sheets` query:
        // on iOS 26 a presented sheet does not resolve through
        // app.sheets.firstMatch (same reason the soreness test asserts on
        // its marker text with the sheets query only as a fallback).
        let sheetTitle = app.navigationBars["Body weight"]
        let didPresent = app.firstToAppear([sheetTitle, app.sheets.firstMatch]) != nil
        XCTAssertTrue(didPresent,
                      "tapping the body weight card should present its log sheet" + elementDump(app))
    }

    func test_chartsSpeakTheirData() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        func element(labeled label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }

        let sessions = element(labeled: "Sessions per week")
        XCTAssertTrue(scrollTo(sessions, in: app), "sessions chart should be one element" + elementDump(app))
        assertSoon((sessions.value as? String ?? "").hasPrefix("This week"),
                      "sessions value: \(String(describing: sessions.value))")

        let volumeLabel = element(labeled: "Volume per week").exists ? "Volume per week" : "Sets per week"
        let volume = element(labeled: volumeLabel)
        XCTAssertTrue(scrollTo(volume, in: app), "volume chart should be one element" + elementDump(app))
        assertSoon((volume.value as? String ?? "").hasPrefix("This week"),
                      "volume value: \(String(describing: volume.value))")

        let card = app.buttons["progress-body-weight-card"]
        XCTAssertTrue(scrollToTap(card, in: app), "body weight card should be reachable")
        assertSoon(card.label.contains("since the first entry"),
                      "card label should speak the change, got: \(card.label)")
        assertSoon(app.staticTexts["BODY WEIGHT"].exists, "card title keeps its own static text")

        card.tap()
        let chart = element(labeled: "Body weight over time")
        XCTAssertTrue(chart.waitForExistence(timeout: UIWait.appear), "log sheet chart should be one element" + elementDump(app))
        let value = chart.value as? String ?? ""
        XCTAssertTrue(value.contains(" to ") || value.contains("1 entry"), "chart value: \(value)")
    }

    // MARK: - Body data, no sessions

    func test_bodyCardsRenderBeforeFirstSession() throws {
        // The per-card gate. This user has logged weight and composition but
        // never finished a workout; the tab must show that data rather than
        // "Nothing yet."
        let app = launch(seed: "--seed-body-only-demo")
        openProgress(in: app)

        XCTAssertTrue(scrollTo(app.staticTexts["BODY WEIGHT"], in: app),
                      "body weight card should render before the first session"
                        + elementDump(app))
        XCTAssertTrue(scrollTo(app.staticTexts["BODY COMPOSITION"], in: app))
        assertSoon(!app.staticTexts["Nothing yet."].exists,
                       "The tab must not collapse to the empty state when body data exists")
    }

    // MARK: - Empty

    func test_emptyState_shownForFreshInstall() throws {
        let app = launch(seed: nil)
        openProgress(in: app)

        XCTAssertTrue(app.staticTexts["Nothing yet."].waitForExistence(timeout: UIWait.appear),
                      "A fresh install should see the Progress empty state" + elementDump(app))
        // The check-in is offered in the empty branch too — a new user is
        // exactly who might record soreness first.
        assertSoon(app.buttons["progress-soreness-checkin"].exists)
    }

    // MARK: - Helpers

    /// Swipe up until `element` exists. The card stack is many screens tall,
    /// so every assertion below the stat strip needs this.
    @discardableResult
    private func scrollTo(_ element: XCUIElement,
                          in app: XCUIApplication,
                          maxDrags: Int = 30) -> Bool {
        var drags = 0
        while !element.exists && drags < maxDrags {
            app.dragUp()
            drags += 1
        }
        return element.waitForExistence(timeout: UIWait.appear)
    }

    /// Drag until `element` can take a tap: whole frame between the status bar
    /// and the tab bar, hittable, and at rest. The stack is a plain VStack, so
    /// `scrollTo` returns at once for a card 2,000 pt down and the tap is left
    /// to XCUITest's own scroll. Each drag ends in a hold, so no momentum is
    /// left to swallow the tap.
    private func scrollToTap(_ element: XCUIElement,
                             in app: XCUIApplication,
                             maxDrags: Int = 20) -> Bool {
        guard element.waitForExistence(timeout: UIWait.appear) else { return false }
        let window = app.windows.firstMatch.frame
        let top = window.minY + 70
        let bottom = app.tabBars.firstMatch.frame.minY - 12
        for _ in 0..<maxDrags {
            let frame = element.frame
            if frame.minY >= top, frame.maxY <= bottom, element.isHittable, element.frame == frame {
                return true
            }
            // Positive moves the content up. Clamped so one drag stays on screen.
            let wanted = frame.midY - (top + bottom) / 2
            let distance = max(-450, min(450, wanted))
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: window.midX, dy: window.midY + distance / 2))
            let end = start.withOffset(CGVector(dx: 0, dy: -distance))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.2)
        }
        return false
    }
}
