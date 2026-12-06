// TodayListScrolling.swift — bring a Today exercise row above the bottom stack.
//
// Since the card pager (showcase 3.1) the header takes about 60% of the
// screen. It scrolls with the list at every text size (showcase 3.3, 3.6), so
// the first exercise row can start below the Start button. An
// `app.swipeUp()` starts on the card and can page it, and the row stays half
// under the Start button: `today-edit-1` read
// {{19.8, 682.0}, {362.5, 123.2}} in UI run 47602521576 and its tap failed.
// This drags the row itself, slowly and with a hold so the list does not
// fling the row up under the header, until its bottom edge clears the top of
// `today-start-workout`.

import XCTest

extension XCUIApplication {

    /// Drags Today's list up by the row until the row sits fully above the
    /// Start button. Returns the number of drags (0 when it already did).
    /// When no Start button is on screen there is nothing to clear and it
    /// returns 0.
    @discardableResult
    func scrollTodayRowAboveBottomStack(_ row: XCUIElement, maxDrags: Int = 8) -> Int {
        let start = buttons["today-start-workout"]
        guard start.exists else { return 0 }
        var drags = 0
        let origin = coordinate(withNormalizedOffset: .zero)
        while row.frame.maxY > start.frame.minY - 8, drags < maxDrags {
            // Grab the list just inside the row's visible top: the row's
            // centre can sit under the bottom stack, and a drag that starts
            // on the Start button scrolls nothing.
            let y = min(row.frame.minY + 12, start.frame.minY - 12)
            let from = origin.withOffset(CGVector(dx: row.frame.midX, dy: y))
            let to = from.withOffset(CGVector(dx: 0, dy: -120))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
            drags += 1
        }
        return drags
    }
}
