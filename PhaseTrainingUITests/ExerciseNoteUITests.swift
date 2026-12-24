import XCTest

/// A note added from an exercise's menu in Log shows under its name.
final class ExerciseNoteUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_addNoteFromTheExerciseMenu() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-onboarded", "--ui-test-reset", "--seed-supersets-demo"]
        app.launch()
        XCTAssertTrue(app.buttons["log-finish"].waitForExistence(timeout: UIWait.appear))

        let name = app.staticTexts["log-exercise-name-0"]
        app.openMenu(on: name, item: "Add note").tap()
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'exercise-note-field'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: UIWait.appear))
        field.typeText("seat 4")
        app.buttons["Done"].tap()
        // The row under the sheet shows the note before the sheet has left,
        // and a press on a covered row opens no menu (run 46171470868).
        XCTAssertTrue(field.waitForNonExistence(timeout: UIWait.appear), "Done should close the note sheet")

        // The note lines sit inside one Button, which merges its children.
        let note = app.buttons["log-exercise-notes-0"]
        XCTAssertTrue(note.waitForExistence(timeout: UIWait.appear))
        assertSoon(note.label.contains("seat 4"), note.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "exercise-note-in-log"
        shot.lifetime = .keepAlways
        add(shot)

        // openMenu fails with this wording when the menu lacks the item.
        _ = app.openMenu(on: name, item: "Edit note")
    }
}
