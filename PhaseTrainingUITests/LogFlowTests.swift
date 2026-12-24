// LogFlowTests.swift — XCUITest coverage for the in-workout LogScreen.
//
// All tests boot the app with `--seed-supersets-demo`, which writes a
// deterministic 5-exercise active session into UserDefaults:
//   idx 0  Bench Press  (superset 1)  set 1 done @ 135x8 RPE 7
//   idx 1  DB Row       (superset 1)  set 1 done @ 55x10 RPE 7
//   idx 2  Back Squat   (solo)        all sets un-done
//   idx 3  Cable Curl   (superset 2)  all sets un-done
//   idx 4  Tricep PD    (superset 2)  all sets un-done
//
// `--ui-test-rest-seconds=2` clamps every exercise's rest to 2s so timer-
// expiry tests fire fast. Pair with `--ui-test-reset` to wipe defaults first
// and `--ui-test-onboarded` to skip the welcome gate.
//
// Test scope: 1 golden-path + 16 edge cases for the 7 log-flow features
// shipped on feature/log-flow-improvements (build 106-ish). See chat
// transcript 2026-05-21 for the requirements.

import XCTest

final class LogFlowTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Launch helpers

    /// Launch into LogScreen with the deterministic superset demo session.
    /// Optional `fastRest: Int` clamps every exercise's rest interval.
    private func launchInLog(fastRest: Int? = nil,
                             extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--ui-test-onboarded",
            "--ui-test-reset",
            "--seed-supersets-demo",
        ]
        if let s = fastRest {
            app.launchArguments.append("--ui-test-rest-seconds=\(s)")
        }
        app.launchArguments += extraArguments
        app.launch()
        // TodayTab routes to .log on bootstrap when store.active != nil.
        // Wait until the Finish button appears — that's our "in LogScreen" signal.
        XCTAssertTrue(
            app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear),
            "should land in LogScreen with seeded session"
        )
        return app
    }

    // MARK: - Golden path

    /// One workout, end-to-end: open how-to, log a set, edit it, delete it,
    /// add a fresh exercise, finish.
    func testGoldenPathWorkout() throws {
        let app = launchInLog()

        // 1. Tap exercise 0 header → detail sheet
        app.staticTexts["log-exercise-name-0"].tap()
        // The detail sheet shows the exercise name as a title; close it via
        // a swipe-down on the sheet.
        let sheet = app.otherElements.containing(.staticText, identifier: nil).firstMatch
        sheet.swipeDown(velocity: .fast)

        // 2. Tap weight TextField for bench set 2 (idx 1) and type a value
        let weightField = app.textFields["log-set-weight-0-1"]
        XCTAssertTrue(weightField.waitForExistence(timeout: UIWait.appear))
        weightField.tapAndType("140")

        // 3. Mark bench set 2 done
        app.buttons["log-set-check-0-1"].tap()

        // 4. Re-open the just-logged set by tapping the set number
        app.staticTexts["log-set-num-0-1"].tap()
        XCTAssertTrue(
            app.textFields["log-set-weight-0-1"].waitForExistence(timeout: UIWait.appear),
            "tapping done row should restore TextFields"
        )

        // 5. Delete it via contextMenu, then confirm (11d 3.1)
        app.openMenu(on: app.staticTexts["log-set-num-0-1"], item: "Delete set").tap()
        confirmDeleteSet(app)

        // 6. Add a fresh exercise via "+ Add exercise"
        let addBtn = app.buttons["log-add-exercise"]
        swipeUntilHittable(app, addBtn)
        addBtn.tap()
        // Pick the first picker row by predicate (any "picker-row-name-*" id).
        let pickerRow = app.staticTexts.matching(
            NSPredicate(format: "identifier BEGINSWITH 'picker-row-name-'")
        ).firstMatch
        XCTAssertTrue(pickerRow.waitForExistence(timeout: UIWait.appear),
                      "ExercisePickerSheet should expose at least one row")
        pickerRow.tap()

        // 7. Finish still visible — session intact after the add.
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))
        // Don't actually tap Finish — the CompleteScreen flow is out of scope
        // for this test. Existence of the button is enough to assert we're
        // still in LogScreen with a coherent session.
    }

    // MARK: - 1. How-to access

    func testTapExerciseHeaderOpensDetail() throws {
        let app = launchInLog()
        app.staticTexts["log-exercise-name-2"].tap()  // squat
        // Assert on the sheet's own Done button. "Back Squat" alone also
        // matches the log row, which let this pass while the tap did nothing.
        XCTAssertTrue(
            app.buttons["Done"].waitForExistence(timeout: UIWait.appear),
            "tap should open detail sheet for Back Squat"
        )
    }

    func testSwapButtonDoesNotOpenDetail() throws {
        let app = launchInLog()
        app.buttons["log-swap-2"].tap()  // swap button on squat
        // Swap opens the picker with the source exercise's name in the title.
        XCTAssertTrue(
            app.staticTexts["Replace Back Squat"].waitForExistence(timeout: UIWait.appear),
            "swap button should open the substitute picker, not the detail sheet"
        )
    }

    /// Weight cells are pre-filled from the set above, and going heavier is
    /// the normal mid-workout edit — so focusing one selects the whole value
    /// and the next keystroke replaces it.
    func testTappingPrefilledWeightSelectsItForOverwrite() throws {
        let app = launchInLog()
        // Bench set 2 carries a propagated weight of 135 (see
        // testReopenSetLeavesAdjacentSetsAlone).
        let weight = app.textFields["log-set-weight-0-1"]
        XCTAssertTrue(weight.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(weight.value as? String, "135", "precondition: the cell is pre-filled")

        weight.tapAndType("145")
        assertSoonEqual(weight.value as? String, "145",
                       "typing over a focused weight should replace it, not merge into it")
    }

    /// Reps forward-fill down the exercise the way weight does: type once,
    /// the sets below follow. Covers the wiring (the rule itself is unit-tested
    /// in SetPropagationTests).
    func testRepsFillForwardToLaterSets() throws {
        let app = launchInLog()
        // Seeded bench: 3 sets at 135x8, set 1 already logged.
        let setTwoReps = app.textFields["log-set-reps-0-1"]
        let setThreeReps = app.textFields["log-set-reps-0-2"]
        XCTAssertTrue(setTwoReps.waitForExistence(timeout: UIWait.appear))
        XCTAssertTrue(setThreeReps.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(setThreeReps.value as? String, "8", "precondition: set 3 carries the seeded 8")

        setTwoReps.tapAndType("10")

        // The fill is debounced until typing pauses, so wait for the value
        // rather than reading it straight away.
        _ = expectation(for: NSPredicate(format: "value == %@", "10"),
                        evaluatedWith: setThreeReps)
        waitForExpectations(timeout: UIWait.appear)
    }

    // MARK: - 2. Edit logged set

    func testReopenSetRetainsValues() throws {
        let app = launchInLog()
        // Bench set 1 is seeded done with weight=135, reps=8, rpe=7.
        app.staticTexts["log-set-num-0-0"].tap()
        let weight = app.textFields["log-set-weight-0-0"]
        XCTAssertTrue(weight.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(weight.value as? String, "135",
                       "reopened set should preserve weight")
    }

    func testReopenSetLeavesAdjacentSetsAlone() throws {
        let app = launchInLog()
        // Reopen bench set 1.
        app.staticTexts["log-set-num-0-0"].tap()
        // Bench set 2 was not done before — its weight field should still be
        // empty (no propagation from the reopen).
        let setTwoWeight = app.textFields["log-set-weight-0-1"]
        XCTAssertTrue(setTwoWeight.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(setTwoWeight.value as? String, "135",
                       "set 2 was pre-populated from seed (weight propagation), reopening set 1 must not change it")
    }

    // MARK: - 3. Rest-timer expiry alert

    /// Scroll a checkDot into view, then tap it.
    /// Drag up until `element` is hittable, at most `maxDrags` times, then
    /// fail with its frame and the window frame. An uncapped loop here once
    /// swiped for 20 min on a local iPhone 17 Pro (iOS 26.4) when
    /// `log-add-exercise` never became hittable. On failure the element tree
    /// is attached so the run shows what sat over the element.
    private func swipeUntilHittable(_ app: XCUIApplication, _ element: XCUIElement,
                                    maxDrags: Int = 12,
                                    file: StaticString = #filePath, line: UInt = #line) {
        if app.scrollUntilHittable(element, maxDrags: maxDrags) { return }
        let exists = element.exists
        let name = exists ? element.identifier : element.description
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "element tree when \(name) stayed unhittable"
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail("\(name) not hittable after \(maxDrags) drags: "
                + "exists=\(exists) frame=\(exists ? element.frame : .zero) "
                + "window=\(app.windows.firstMatch.frame)",
                file: file, line: line)
    }

    private func tapSetCheck(_ app: XCUIApplication, ex: Int, set: Int) {
        let btn = app.buttons["log-set-check-\(ex)-\(set)"]
        XCTAssertTrue(btn.waitForExistence(timeout: UIWait.appear),
                      "check dot \(ex)-\(set) should exist")
        swipeUntilHittable(app, btn)
        btn.tap()
    }

    func testRestExpiryShowsDoneFlash() throws {
        // The DONE card normally shows for 1.2 s. On a cold CI runner the tap's
        // idle wait and each accessibility query can each take longer than
        // that, so the test missed the card on both attempts of main run
        // 45094984296. `--ui-test-done-flash-seconds` holds DONE for 30 s, and
        // `log-rest-add15` is on both the REST and DONE cards, so the first
        // check holds however late the query runs.
        let restSeconds = 6
        let app = launchInLog(fastRest: restSeconds,
                              extraArguments: ["--ui-test-done-flash-seconds=30"])
        tapSetCheck(app, ex: 2, set: 0)
        XCTAssertTrue(
            app.buttons["log-rest-add15"].waitForExistence(timeout: UIWait.appear),
            "rest card should appear after first set done"
        )
        XCTAssertTrue(
            app.staticTexts["DONE"].waitForExistence(timeout: TimeInterval(restSeconds + 10)),
            "DONE flash card should appear once the \(restSeconds) s rest expires"
        )
    }

    func testSkipBeforeExpirySuppressesAlert() throws {
        // A long rest, so only Skip can end it.
        let app = launchInLog(fastRest: 600)
        tapSetCheck(app, ex: 2, set: 0)
        let skip = app.buttons["log-rest-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: UIWait.appear))
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: UIWait.appear), "Skip should close the rest card")
        XCTAssertFalse(app.staticTexts["DONE"].waitForExistence(timeout: 3),
                       "skipping the timer before expiry must not fire the alert")
    }

    // MARK: - 4. No auto-rest after an exercise's last set

    /// On the final set of an exercise, no rest card should start.
    func testNoAutoRestOnFinalExercise() throws {
        let app = launchInLog(fastRest: 600)
        // Pushdown (idx 4) is the last exercise. Mark all three sets done.
        for setIdx in 0..<3 {
            app.buttons["log-set-check-4-\(setIdx)"].tap()
        }
        // No rest card anywhere now (the last toggle was the exercise's final set).
        assertSoon(!app.buttons["log-rest-add15"].exists,
                       "no rest card after final set of final exercise")
    }

    /// Finishing an exercise that is not the last one should not start a
    /// rest either: the walk to the next station is the rest.
    func testNoAutoRestAfterLastSetOfMiddleExercise() throws {
        let app = launchInLog(fastRest: 600)
        // Bench (idx 0) and Row (idx 1) are superset 1 with set 1 done.
        // Round 2 still rests, since both have set 3 to come.
        app.buttons["log-set-check-0-1"].tap()
        app.buttons["log-set-check-1-1"].tap()
        XCTAssertTrue(app.buttons["log-rest-add15"].waitForExistence(timeout: UIWait.appear),
                      "rest should start between rounds")
        // Round 3 finishes both exercises with squat, curl and pushdown
        // still owed: no rest, and the round-2 rest is cleared.
        app.buttons["log-set-check-0-2"].tap()
        app.buttons["log-set-check-1-2"].tap()
        assertSoon(!app.buttons["log-rest-add15"].exists,
                       "no rest after the last set of a middle exercise")
    }

    /// Inside a superset, completing one member's set should NOT start a
    /// rest while siblings still owe that round.
    func testNoAutoRestMidSupersetRound() throws {
        let app = launchInLog(fastRest: 600)
        // Bench (idx 0) and Row (idx 1) form superset 1. Both have set 1
        // done already. Mark bench set 2 done — Row set 2 is still owed,
        // so no rest card.
        app.buttons["log-set-check-0-1"].tap()
        // Briefly wait — the rest card would appear within ~0.5s if it were
        // going to. waitForExistence(timeout: 1) returns false if not seen.
        let restCard = app.buttons["log-rest-add15"]
        XCTAssertFalse(restCard.waitForExistence(timeout: 1),
                       "rest should be suppressed mid-superset round")
    }

    // MARK: - 5. Add exercise mid-workout

    func testAddExerciseAppendsAtEnd() throws {
        let app = launchInLog()
        // 5 exercises before — pushdown is at idx 4. Confirm.
        assertSoon(app.staticTexts["log-exercise-name-4"].exists)
        assertSoon(!app.staticTexts["log-exercise-name-5"].exists)

        let addBtn = app.buttons["log-add-exercise"]
        swipeUntilHittable(app, addBtn)
        addBtn.tap()
        let firstPick = app.staticTexts.matching(
            NSPredicate(format: "identifier BEGINSWITH 'picker-row-name-'")
        ).firstMatch
        XCTAssertTrue(firstPick.waitForExistence(timeout: UIWait.appear))
        firstPick.tap()

        // After picking, an idx-5 exercise name should now exist.
        XCTAssertTrue(
            app.staticTexts["log-exercise-name-5"].waitForExistence(timeout: UIWait.appear),
            "picked exercise should appear at idx 5"
        )
    }

    func testAddExercisePickerDismissesCleanly() throws {
        let app = launchInLog()
        let addBtn = app.buttons["log-add-exercise"]
        swipeUntilHittable(app, addBtn)
        addBtn.tap()
        // Dismiss with a swipe-down on the sheet.
        let sheet = app.otherElements.containing(.button, identifier: nil).firstMatch
        sheet.swipeDown(velocity: .fast)
        // Back in LogScreen — Finish button visible, no new exercise.
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))
        assertSoon(!app.staticTexts["log-exercise-name-5"].exists,
                       "dismissing the picker should not insert an exercise")
    }

    // MARK: - 6. Edit rest duration

    /// Tap the time readout, pick a preset → countdown restarts from now
    /// with the new duration. fastRest=8 (vs the 2s used by expiry-flash
    /// tests) gives XCTest's tap+idle loop enough time to open the Menu
    /// and select a preset before the original window auto-expires; with
    /// fastRest=2 the rest expires mid-Menu and the preset Buttons disappear
    /// before XCTest can locate them. Picking 30s then takes the new
    /// duration, so the post-preset assertion still works.
    func testRestPresetRestartsCountdown() throws {
        // 60 s to start with, then the 3 min preset: a readout above 1:00 can
        // only come from the preset, for the next two minutes.
        let app = launchInLog(fastRest: 60)
        tapSetCheck(app, ex: 2, set: 0)
        pickPreset(180, in: app)
        assertSoon(self.restSeconds(app) > 60, "picking 3 min should restart the countdown")
    }

    func testAdd15WorksAfterPresetOverride() throws {
        let app = launchInLog(fastRest: 60)
        tapSetCheck(app, ex: 2, set: 0)
        pickPreset(180, in: app)
        assertSoon(self.restSeconds(app) > 60, "picking 3 min should restart the countdown")
        // Four taps put the readout above 3:00 for the next minute.
        for _ in 0..<4 { app.buttons["log-rest-add15"].tap() }
        assertSoon(self.restSeconds(app) > 180, "+15 should add to the preset's countdown")
    }

    /// Opens the time readout's menu on the rest card and picks a preset.
    private func pickPreset(_ seconds: Int, in app: XCUIApplication,
                            file: StaticString = #filePath, line: UInt = #line) {
        let time = app.buttons["log-rest-time"]
        XCTAssertTrue(time.waitForExistence(timeout: UIWait.appear), "the rest card should show its time", file: file, line: line)
        time.tap()
        let preset = app.buttons["log-rest-preset-\(seconds)"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: UIWait.appear), "the menu should list the preset", file: file, line: line)
        preset.tap()
    }

    /// Seconds left on the rest card, read from its "m:ss" readout.
    private func restSeconds(_ app: XCUIApplication) -> Int {
        let time = app.buttons["log-rest-time"]
        guard time.exists else { return 0 }
        let parts = time.label.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    // MARK: - 7. Delete logged set

    /// The menu's "Delete set" opens a "Delete set?" alert (11d 3.1); the set
    /// goes only after its Delete button.
    private func confirmDeleteSet(_ app: XCUIApplication) {
        let confirm = app.alerts["Delete set?"].buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: UIWait.appear), "Delete set should ask before deleting")
        confirm.tap()
    }

    func testDeleteSetRenumbers() throws {
        let app = launchInLog()
        // Bench has sets 1, 2, 3. Delete set 2.
        app.openMenu(on: app.staticTexts["log-set-num-0-1"], item: "Delete set").tap()
        confirmDeleteSet(app)
        // After delete, the row at idx 1 should be the former set 3 (now num=2).
        let setNum1 = app.staticTexts["log-set-num-0-1"]
        XCTAssertTrue(setNum1.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(setNum1.label, "2",
                       "set 3 should renumber to 2 after deleting set 2")
        // And there should be no set at idx 2 anymore.
        // Wait out the removal animation; an immediate .exists read the
        // leaving row once (2026-11-01) and failed a correct delete.
        XCTAssertTrue(app.staticTexts["log-set-num-0-2"].waitForNonExistence(timeout: UIWait.appear),
                      "only 2 sets remain after delete")
    }

    func testDeleteRestingSetClearsRest() throws {
        let app = launchInLog(fastRest: 600)
        // Squat set 1 done, so the rest starts anchored to it.
        tapSetCheck(app, ex: 2, set: 0)
        XCTAssertTrue(app.buttons["log-rest-add15"].waitForExistence(timeout: UIWait.appear))
        app.openMenu(on: app.staticTexts["log-set-num-2-0"], item: "Delete set").tap()
        confirmDeleteSet(app)
        // The row it was anchored to is gone.
        assertSoon(!app.buttons["log-rest-add15"].exists, "deleting the resting set should clear the rest card")
    }

    // MARK: - Cross-cutting

    /// Test that backgrounding the app and bringing it back doesn't double-
    /// fire the expiry alert. Best-effort — XCUITest backgrounding is
    /// known-flaky on some sim configurations.
    func testBackgroundingDoesNotDoubleFireAlert() throws {
        let restSeconds = 20
        let app = launchInLog(fastRest: restSeconds)
        tapSetCheck(app, ex: 2, set: 0)
        XCTAssertTrue(app.buttons["log-rest-add15"].waitForExistence(timeout: UIWait.appear))

        // Background past the expiry, then come back.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: UIWait.appear)
                      || app.state == .runningBackgroundSuspended)
        Thread.sleep(forTimeInterval: TimeInterval(restSeconds + 2))
        app.activate()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))
        // The DONE card may show once; it must go and stay gone.
        assertSoon(!app.buttons["log-rest-add15"].exists, "the rest card should not be stuck after the expiry")
        XCTAssertFalse(app.buttons["log-rest-add15"].waitForExistence(timeout: 3), "the expiry must not fire twice")
    }

    func testDiscardWorkoutPromptsConfirmation() throws {
        let app = launchInLog()
        app.buttons["log-cancel"].tap()
        // SwiftUI .alert exposes its buttons via app.buttons (not sheets).
        XCTAssertTrue(
            app.buttons["Discard"].waitForExistence(timeout: UIWait.appear),
            "X button should open discard confirmation alert"
        )
        app.buttons["Keep going"].tap()
        // Still in LogScreen.
        assertSoon(app.buttons["log-finish"].exists,
                      "Keep going should dismiss the alert and leave LogScreen intact")
    }
}
