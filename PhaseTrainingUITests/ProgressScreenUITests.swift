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

import XCTest

final class ProgressScreenUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Populated

    func test_progressTab_rendersCardStack() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        // Above the fold.
        XCTAssertTrue(app.staticTexts["WEEK"].waitForExistence(timeout: 5),
                      "stat strip should render" + elementDump(app))
        XCTAssertTrue(app.staticTexts["TOTAL"].exists)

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
        XCTAssertTrue(headers[0].waitForExistence(timeout: 5),
                      "This week header should render" + elementDump(app))
        var lastY = -CGFloat.greatestFiniteMagnitude
        for (header, group) in zip(headers, groups) {
            XCTAssertTrue(header.exists, "\(group.1) header should render" + elementDump(app))
            XCTAssertEqual(header.label, group.1)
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
        XCTAssertTrue(card.waitForExistence(timeout: 5),
                      "the year calendar card should render" + elementDump(app))
        let block = app.descendants(matching: .any)["year-calendar-block-0"]
        XCTAssertTrue(block.exists, "the card should list its first block" + elementDump(app))
        let thisWeek = app.staticTexts["progress-group-this-week"]
        XCTAssertTrue(thisWeek.exists)
        XCTAssertLessThan(block.frame.minY, thisWeek.frame.minY,
                          "the year sits above the This week group")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "year-calendar-no-sport"
        shot.lifetime = .keepAlways
        add(shot)

        let edit = app.buttons["year-calendar-edit-months"]
        XCTAssertTrue(edit.exists, "the card should offer the Seasons editor")
        XCTAssertEqual(edit.label, "Set your season phase", "the seed has no primary sport")
        edit.tap()
        XCTAssertTrue(app.navigationBars["Seasons"].waitForExistence(timeout: 5),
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
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "the card should offer the Seasons editor")
        edit.tap()
        pickMonth(app, menu: "season-months-start-alpine-skiing", month: "December")
        pickMonth(app, menu: "season-months-end-alpine-skiing", month: "March")
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 4), "the Seasons sheet should have Done")
        done.tap()

        let offSeason = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Off-season'")).firstMatch
        XCTAssertTrue(scrollToTap(offSeason, in: app), "an Off-season row should list" + elementDump(app))
        offSeason.tap()

        let size = app.buttons["goal-size"]
        XCTAssertTrue(size.waitForExistence(timeout: 6), "the phase sheet should offer Muscle size" + elementDump(app))
        XCTAssertTrue(app.staticTexts["WHAT IT BUILDS"].exists)
        size.tap()
        let open = XCTAttachment(screenshot: app.screenshot())
        open.name = "phase-sheet-open"
        open.lifetime = .keepAlways
        add(open)

        app.buttons["Done"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Off-season'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("Muscle size focus"), "row label was: \(row.label)")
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
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "the card should offer the Seasons editor")
        edit.tap()
        let eventPrep = app.buttons["season-chip-alpine-skiing-event_prep"]
        XCTAssertTrue(eventPrep.waitForExistence(timeout: 6), "the Event prep chip should show" + elementDump(app))
        eventPrep.tap()
        XCTAssertTrue(eventPrep.isSelected, "the Event prep pick should land")

        pickMonth(app, menu: "season-months-start-alpine-skiing", month: "December")
        pickMonth(app, menu: "season-months-end-alpine-skiing", month: "March")
        let derived = app.descendants(matching: .any)["season-derived-alpine-skiing"]
        XCTAssertTrue(derived.waitForExistence(timeout: 6),
                      "both months should land and replace the chips" + elementDump(app))
    }

    private func pickMonth(_ app: XCUIApplication, menu id: String, month: String) {
        let menu = app.buttons[id]
        XCTAssertTrue(menu.waitForExistence(timeout: 6), "'\(id)' should appear")
        menu.tap()
        let item = app.buttons[month]
        XCTAssertTrue(item.waitForExistence(timeout: 4), "'\(month)' should be in the menu")
        item.tap()
    }

    func test_progressTab_volumeCardShowsVolumeNotSetsWhenWeightsLogged() throws {
        // The card swaps its title AND its series when no weights exist. The
        // seed logs weights, so it must be the volume form.
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        XCTAssertTrue(scrollTo(app.staticTexts["VOLUME / WEEK"], in: app))
        XCTAssertFalse(app.staticTexts["SETS / WEEK"].exists,
                       "Weighted sets were logged, so the fallback series must not be used")
    }

    /// The heatmap sits at the top and a shaded day opens its session. The
    /// seed logs sessions 1 and 4 days back, so on the 1st through the 4th
    /// of a month they can all fall in the previous month; page back then.
    func test_heatmap_tapDayOpensSession() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        XCTAssertTrue(app.staticTexts["TRAINING DAYS"].waitForExistence(timeout: 5),
                      "heatmap card should render" + elementDump(app))
        XCTAssertFalse(app.buttons["progress-heatmap-next"].isEnabled,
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
        XCTAssertTrue(app.navigationBars["Edit session"].waitForExistence(timeout: 5),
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
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 5),
                      "See all sessions should present HistoryScreen" + elementDump(app))
    }

    /// History from the header, without scrolling past the card stack.
    func test_headerHistory_opensHistoryWithoutScrolling() throws {
        let app = launch(seed: "--seed-progress-demo")
        openProgress(in: app)

        let history = app.buttons["progress-header-history"]
        XCTAssertTrue(history.waitForExistence(timeout: 5),
                      "header History should show on first paint" + elementDump(app))
        XCTAssertTrue(history.isHittable, "header History should be on screen")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "progress-header-history"
        shot.lifetime = .keepAlways
        add(shot)
        history.tap()

        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 5),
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
        XCTAssertTrue(eyebrow.waitForExistence(timeout: 5),
                      "the header should render" + elementDump(app))
        XCTAssertTrue(history.exists, "header History should render" + elementDump(app))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "progress-header-largest-text"
        shot.lifetime = .keepAlways
        add(shot)

        // About 13 pt tall at the default size: a small frame here means the
        // launch argument was ignored and the check below proves nothing.
        XCTAssertGreaterThan(eyebrow.frame.height, 24, "the text size should apply")
        XCTAssertFalse(eyebrow.frame.intersects(history.frame),
                       "PROGRESS \(eyebrow.frame) and HISTORY \(history.frame) should not overlap")
        XCTAssertTrue(history.isHittable, "header History should be on screen")
    }

    /// Program quality 4.12 and 4.15: the training days grid, the sessions
    /// chart, the top exercises, the History check row and Recent PRs at the
    /// smallest and largest accessibility sizes. The screenshots carry the
    /// wrapping checks. The assertions cover the exercise row, whose chart
    /// moves under its text, and the History check row, which wraps.
    /// One test per size: both sizes in one test ran past the 3 minute
    /// allowance on CI.
    func test_cardsAtTheSmallestAccessibilityTextSize() throws {
        checkCards(at: "AccessibilityM")
    }

    func test_cardsAtTheLargestTextSize() throws {
        checkCards(at: "AccessibilityXXXL")
    }

    private func checkCards(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let historyCheck = app.buttons["progress-history-check"]
        for (header, name) in [(app.staticTexts["TRAINING DAYS"], "days"),
                               (app.staticTexts["SESSIONS / WEEK"], "sessions"),
                               (app.staticTexts["VOLUME / WEEK"], "volume"),
                               (app.staticTexts["TOP EXERCISES"], "exercises"),
                               (historyCheck, "history-check"),
                               (app.staticTexts["RECENT PRs"], "prs")] {
            XCTAssertTrue(header.waitForExistence(timeout: 5),
                          "\(name) should render at \(size)" + elementDump(app))
            bringToTop(header, in: app)
            attach(app, name: "progress-\(name)-\(size)")
        }

        let row = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'progress-top-exercise-'")).firstMatch
        XCTAssertTrue(row.exists, "a top exercise should render" + elementDump(app))
        if size == "AccessibilityM" {
            // 88 pt with the chart beside a cut meta line, 125 pt stacked.
            XCTAssertGreaterThan(row.frame.height, 110,
                                 "the meta line should wrap with the chart under it")
            // 27 pt on one cut line, 53 pt wrapped to two.
            XCTAssertGreaterThan(historyCheck.frame.height, 40,
                                 "the History check row should wrap")
        }
    }

    /// Program quality 4.17: the recovery card and Recent Sessions at the
    /// smallest and largest accessibility sizes. One card and one size per
    /// test keeps each well inside the 3 minute allowance on CI.
    func test_recoveryAtTheSmallestAccessibilityTextSize() throws {
        checkRecovery(at: "AccessibilityM")
    }

    func test_recoveryAtTheLargestTextSize() throws {
        checkRecovery(at: "AccessibilityXXXL")
    }

    func test_recentSessionsAtTheSmallestAccessibilityTextSize() throws {
        checkRecentSessions(at: "AccessibilityM")
    }

    func test_recentSessionsAtTheLargestTextSize() throws {
        checkRecentSessions(at: "AccessibilityXXXL")
    }

    private func checkRecovery(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let recovery = app.staticTexts["RECOVERY"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 5),
                      "the recovery card should render at \(size)" + elementDump(app))
        bringToTop(recovery, in: app)
        attach(app, name: "progress-recovery-stats-\(size)")
        XCTAssertGreaterThanOrEqual(app.staticTexts["FRESH MUSCLE GROUPS"].frame.minY,
                                    app.staticTexts["SINCE LAST WORKOUT"].frame.maxY,
                                    "the two stat tiles should stack")

        let muscles = app.staticTexts["MUSCLE GROUPS"]
        XCTAssertTrue(muscles.waitForExistence(timeout: 5),
                      "the recovery list should render at \(size)" + elementDump(app))
        bringToTop(muscles, in: app)
        attach(app, name: "progress-recovery-\(size)")
        // The names with the longest words. They sit next to each other, so
        // one screenshot holds both.
        bringToTop(app.staticTexts["recovery-name-lats"], in: app)
        attach(app, name: "progress-recovery-long-names-\(size)")
        for slug in ["lats", "pec-major-clav"] {
            let name = app.staticTexts["recovery-name-\(slug)"]
            let percent = app.staticTexts["recovery-percent-\(slug)"]
            XCTAssertTrue(name.exists && percent.exists, "\(slug) should list" + elementDump(app))
            XCTAssertGreaterThanOrEqual(percent.frame.minY, name.frame.maxY,
                                        "the \(slug) percentage should sit under its name")
        }
    }

    private func checkRecentSessions(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let sessions = app.staticTexts["RECENT SESSIONS"]
        XCTAssertTrue(sessions.waitForExistence(timeout: 5), "Recent Sessions should render" + elementDump(app))
        bringToTop(sessions, in: app)
        attach(app, name: "progress-recent-sessions-\(size)")
        let date = app.staticTexts["recent-session-date"].firstMatch
        let name = app.staticTexts["recent-session-name"].firstMatch
        XCTAssertTrue(date.exists && name.exists, "a session should list" + elementDump(app))
        XCTAssertGreaterThanOrEqual(name.frame.minY, date.frame.maxY,
                                    "the session name should sit under its date")
    }

    /// Program quality 4.18: the recovery offer and Recent Feedback at the
    /// smallest and largest accessibility sizes, one card and size per test.
    func test_recoveryOfferAtTheSmallestAccessibilityTextSize() throws {
        checkRecoveryOffer(at: "AccessibilityM")
    }

    func test_recoveryOfferAtTheLargestTextSize() throws {
        checkRecoveryOffer(at: "AccessibilityXXXL")
    }

    func test_recentFeedbackAtTheSmallestAccessibilityTextSize() throws {
        checkRecentFeedback(at: "AccessibilityM")
    }

    func test_recentFeedbackAtTheLargestTextSize() throws {
        checkRecentFeedback(at: "AccessibilityXXXL")
    }

    private func checkRecoveryOffer(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)")
        openProgress(in: app)

        let title = app.staticTexts["Capture recovery data"]
        XCTAssertTrue(title.waitForExistence(timeout: 5),
                      "the recovery offer should render at \(size)" + elementDump(app))
        bringToTop(title, in: app)
        attach(app, name: "progress-recovery-offer-\(size)")
        let on = app.buttons["progress-recovery-preprompt-on"]
        let off = app.buttons["progress-recovery-preprompt-off"]
        XCTAssertTrue(on.exists && off.exists, "both answers should render" + elementDump(app))
        bringToTop(on, in: app)
        attach(app, name: "progress-recovery-offer-buttons-\(size)")
        XCTAssertGreaterThanOrEqual(off.frame.minY, on.frame.maxY,
                                    "Not now should sit under Turn on")
    }

    private func checkRecentFeedback(at size: String) {
        let app = launch(seed: "--seed-progress-demo",
                         textSize: "UICTContentSizeCategory\(size)",
                         extra: ["--seed-feedback-demo"])
        openProgress(in: app)

        let title = app.staticTexts["RECENT FEEDBACK"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Recent Feedback should render" + elementDump(app))
        bringToTop(title, in: app)
        attach(app, name: "progress-recent-feedback-\(size)")
        let hurt = app.staticTexts["recent-feedback-hurt"].firstMatch
        let note = app.staticTexts["recent-feedback-note"].firstMatch
        let date = app.staticTexts["recent-feedback-date"].firstMatch
        XCTAssertTrue(hurt.exists && note.exists && date.exists,
                      "the newest entry should list" + elementDump(app))
        bringToTop(note, in: app)
        attach(app, name: "progress-recent-feedback-note-\(size)")
        XCTAssertGreaterThanOrEqual(note.frame.minY, hurt.frame.maxY)
        XCTAssertGreaterThanOrEqual(date.frame.minY, note.frame.maxY,
                                    "the date should sit under the note")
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
        XCTAssertTrue(search.waitForExistence(timeout: 5),
                      "History should show a search field" + elementDump(app))
        XCTAssertTrue(app.staticTexts["7 SESSIONS"].exists, "seed has seven sessions")

        search.tap()
        search.typeText("zzzz")
        XCTAssertTrue(app.staticTexts["NO MATCHES"].waitForExistence(timeout: 3),
                      "a query matching nothing should say so" + elementDump(app))
        XCTAssertTrue(app.staticTexts["0 SESSIONS"].exists)
        add(XCTAttachment(screenshot: app.screenshot()))

        app.buttons["history-clear-filters"].tap()
        search.tap()
        search.typeText("squat\n")
        XCTAssertTrue(app.staticTexts["7 SESSIONS"].waitForExistence(timeout: 3),
                      "every seeded session has a squat" + elementDump(app))

        let toggles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'history-toggle-'"))
        XCTAssertGreaterThan(toggles.count, 0)
        toggles.element(boundBy: 0).tap()

        let save = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-save-routine-'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 3),
                      "an expanded session should offer Save as routine" + elementDump(app))
        add(XCTAttachment(screenshot: app.screenshot()))
        save.tap()
        // The button carries its own accessibility label, so the visible
        // "Saved to Library" title is read through `label`.
        let saved = NSPredicate(format: "label CONTAINS 'saved to Library' AND isEnabled == false")
        expectation(for: saved, evaluatedWith: save)
        waitForExpectations(timeout: 3)
        add(XCTAttachment(screenshot: app.screenshot()))

        app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-repeat-'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: 10),
                      "Repeat should open Log" + elementDump(app))
        XCTAssertTrue(app.staticTexts["log-exercise-name-0"].waitForExistence(timeout: 3))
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
        let didPresent = sheetTitle.waitForExistence(timeout: 5) || app.sheets.firstMatch.exists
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
        XCTAssertTrue((sessions.value as? String ?? "").hasPrefix("This week"),
                      "sessions value: \(String(describing: sessions.value))")

        let volumeLabel = element(labeled: "Volume per week").exists ? "Volume per week" : "Sets per week"
        let volume = element(labeled: volumeLabel)
        XCTAssertTrue(scrollTo(volume, in: app), "volume chart should be one element" + elementDump(app))
        XCTAssertTrue((volume.value as? String ?? "").hasPrefix("This week"),
                      "volume value: \(String(describing: volume.value))")

        let card = app.buttons["progress-body-weight-card"]
        XCTAssertTrue(scrollToTap(card, in: app), "body weight card should be reachable")
        XCTAssertTrue(card.label.contains("since the first entry"),
                      "card label should speak the change, got: \(card.label)")
        XCTAssertTrue(app.staticTexts["BODY WEIGHT"].exists, "card title keeps its own static text")

        card.tap()
        let chart = element(labeled: "Body weight over time")
        XCTAssertTrue(chart.waitForExistence(timeout: 5), "log sheet chart should be one element" + elementDump(app))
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
        XCTAssertFalse(app.staticTexts["Nothing yet."].exists,
                       "The tab must not collapse to the empty state when body data exists")
    }

    // MARK: - Empty

    func test_emptyState_shownForFreshInstall() throws {
        let app = launch(seed: nil)
        openProgress(in: app)

        XCTAssertTrue(app.staticTexts["Nothing yet."].waitForExistence(timeout: 5),
                      "A fresh install should see the Progress empty state" + elementDump(app))
        // The check-in is offered in the empty branch too — a new user is
        // exactly who might record soreness first.
        XCTAssertTrue(app.buttons["progress-soreness-checkin"].exists)
    }

    // MARK: - Helpers

    private func launch(seed: String?, textSize: String? = nil,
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

    private func openProgress(in app: XCUIApplication) {
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 10), "Progress tab should exist")
        progress.tap()
    }

    /// Bring `element` near the top, so its card fills the screen. Swipes
    /// cover the distance while it is off screen. Then each drag is slow and
    /// ends in a hold: a fast one carries the title off the top.
    private func bringToTop(_ element: XCUIElement, in app: XCUIApplication) {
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

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Swipe up until `element` exists. The card stack is many screens tall,
    /// so every assertion below the stat strip needs this.
    @discardableResult
    private func scrollTo(_ element: XCUIElement,
                          in app: XCUIApplication,
                          maxSwipes: Int = 12) -> Bool {
        var swipes = 0
        while !element.exists && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
        return element.waitForExistence(timeout: 3)
    }

    /// Drag until `element` can take a tap: whole frame between the status bar
    /// and the tab bar, hittable, and at rest. The stack is a plain VStack, so
    /// `scrollTo` returns at once for a card 2,000 pt down and the tap is left
    /// to XCUITest's own scroll. Each drag ends in a hold, so no momentum is
    /// left to swallow the tap.
    private func scrollToTap(_ element: XCUIElement,
                             in app: XCUIApplication,
                             maxDrags: Int = 20) -> Bool {
        guard element.waitForExistence(timeout: 5) else { return false }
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

    /// Per the repo's XCUITest recipe: put the element dump in the failure
    /// message so a missing-vs-renamed element is diagnosed in one run.
    private func elementDump(_ app: XCUIApplication) -> String {
        let texts = app.staticTexts.allElementsBoundByIndex
            .prefix(40)
            .map { "\($0.identifier)|\($0.label)" }
            .joined(separator: ", ")
        return "; visible text: " + texts
    }
}
