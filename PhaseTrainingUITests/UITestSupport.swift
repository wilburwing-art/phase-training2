// UITestSupport.swift: waits, scrolling, typing and menus shared by every UI test.
//
// CI history (716 runs, 2026-09-26 to 2026-12-24) put nearly every UI flake in
// one of four shapes. Use these helpers so a new test does not add a fifth.
//
// 1. A short wait on a cold simulator. One element query took 1 to 5 s in the
//    first cases of a shard, so a 3 s wait looked once or twice. Waits for
//    something that should appear use `UIWait.appear`; a wait that succeeds
//    returns at once, so the length costs time only on a real failure.
// 2. An instant read after a tap (`XCTAssertTrue(x.isSelected)`), which races
//    the re-render. Use `assertSoon` / `assertSoonEqual`.
// 3. A tap while a flick is still gliding, which only stops the scroll. Use
//    `scrollUntilHittable`, whose drags end in a hold.
// 4. An assertion on a state that ends by itself (a countdown phase, a flash).
//    Launch with the hook that keeps the state on screen instead.

import XCTest

enum UIWait {
    /// For anything that should appear or become true.
    static let appear: TimeInterval = 30
}

/// Polls until `condition` holds. Same meaning as XCTAssertTrue, except that
/// the screen gets time to catch up with the last tap.
func assertSoon(_ condition: @autoclosure () -> Bool,
                _ message: @autoclosure () -> String = "",
                timeout: TimeInterval = UIWait.appear,
                file: StaticString = #filePath, line: UInt = #line) {
    if poll(timeout, condition) { return }
    XCTFail("still false after \(Int(timeout)) s: \(message())", file: file, line: line)
}

/// Polls until both sides match. Same meaning as XCTAssertEqual.
func assertSoonEqual<T: Equatable>(_ value: @autoclosure () -> T, _ expected: @autoclosure () -> T,
                                   _ message: @autoclosure () -> String = "",
                                   timeout: TimeInterval = UIWait.appear,
                                   file: StaticString = #filePath, line: UInt = #line) {
    var last = value()
    let want = expected()
    if last == want || poll(timeout, { last = value(); return last == want }) { return }
    XCTFail("\(last) is not \(want) after \(Int(timeout)) s. \(message())", file: file, line: line)
}

private func poll(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
        if condition() { return true }
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    } while Date() < deadline
    return condition()
}

extension XCUIElement {

    /// Taps the field, waits for its keyboard focus, then types. `typeText`
    /// right after `tap` failed with "Neither element nor any descendant has
    /// keyboard focus" when the keyboard came up late.
    func tapAndType(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        tap()
        assertSoon(self.hasKeyboardFocus, "no keyboard focus on \(self)", file: file, line: line)
        typeText(text)
    }

    private var hasKeyboardFocus: Bool { (value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
}

extension XCUIApplication {

    /// Drags the content up until `element` takes a tap. Each drag ends in a
    /// hold, so no glide is left to swallow the tap that follows. Returns
    /// false when `maxDrags` ran out.
    @discardableResult
    func scrollUntilHittable(_ element: XCUIElement, maxDrags: Int = 20) -> Bool {
        for _ in 0..<maxDrags {
            if element.exists && element.isHittable { return true }
            dragUp()
        }
        return element.exists && element.isHittable
    }

    /// One drag of about half a screen that stops where it ends.
    func dragUp() {
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0.2)
    }

    /// Waits until one of `elements` exists and returns it, nil at the timeout.
    func firstToAppear(_ elements: [XCUIElement], timeout: TimeInterval = UIWait.appear) -> XCUIElement? {
        var found: XCUIElement?
        _ = poll(timeout) { found = elements.first { $0.exists }; return found != nil }
        return found
    }

    /// Long-presses `element` and returns the menu's `item` once it can take a
    /// tap. The press waits for the element to stop moving: a press that lands
    /// while a sheet or the keyboard is leaving opens no menu. It presses a
    /// second time when no menu opened: in run 51549741398 the screen stood
    /// still for 13 s from the press on, and iOS saw no long press.
    func openMenu(on element: XCUIElement, item: String,
                  file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        var last = CGRect.null
        assertSoon({
            guard element.exists, element.isHittable else { last = .null; return false }
            defer { last = element.frame }
            return element.frame == last
        }(), "\(element) never settled for a long press", file: file, line: line)
        element.press(forDuration: 1.0)
        let button = buttons[item]
        if !button.waitForExistence(timeout: 10), element.isHittable { element.press(forDuration: 1.0) }
        assertSoon(button.exists && button.isHittable, "the long press on \(element) should open a menu with \(item)",
                   file: file, line: line)
        return button
    }
}
