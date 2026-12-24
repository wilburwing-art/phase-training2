import XCTest

/// Profile > Voice (voice 2.1): the sheet opens from the APP group, cues
/// start off, turning them on shows the cue levels, and the choice sticks on
/// the row after Done.
final class VoiceSettingsUITests: XCTestCase {

    func test_turnCuesOnAndPickFullLevel() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset"]
        app.launch()

        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: UIWait.appear))
        profile.tap()

        let row = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Voice")).firstMatch
        app.scrollUntilHittable(row)
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear), "Voice row should exist")
        assertSoon(row.label.contains("Cues off"), row.label)
        row.tap()

        let cues = app.switches["voice.cues"]
        XCTAssertTrue(cues.waitForExistence(timeout: UIWait.appear))
        assertSoonEqual(cues.value as? String, "0")
        assertSoon(!app.buttons["voice.level.full"].exists, "levels stay hidden while cues are off")
        assertSoon(app.buttons["voice.pick.automatic"].exists)
        assertSoon(app.buttons["voice.sample"].exists)

        cues.switches.firstMatch.tap()
        assertSoonEqual(cues.value as? String, "1")
        let full = app.buttons["voice.level.full"]
        XCTAssertTrue(full.waitForExistence(timeout: UIWait.appear))
        full.tap()
        assertSoon(full.isSelected)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "voice-settings-sheet"
        add(shot)

        app.buttons["Done"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: UIWait.appear))
        assertSoon(row.label.contains("Cues on"), row.label)
    }
}
