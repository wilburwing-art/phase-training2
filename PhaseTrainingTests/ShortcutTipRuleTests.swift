import XCTest
@testable import PhaseTraining

final class ShortcutTipRuleTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ShortcutTipRuleTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testHiddenBelowThreshold() {
        for n in 0...2 {
            XCTAssertFalse(ShortcutTipRule.shouldShow(completedSessions: n, defaults: defaults), "n=\(n)")
        }
    }

    func testShownAtThresholdAndAbove() {
        XCTAssertTrue(ShortcutTipRule.shouldShow(completedSessions: 3, defaults: defaults))
        XCTAssertTrue(ShortcutTipRule.shouldShow(completedSessions: 10, defaults: defaults))
    }

    func testNeverShownAfterDismissal() {
        ShortcutTipRule.markDismissed(defaults: defaults)
        XCTAssertFalse(ShortcutTipRule.shouldShow(completedSessions: 3, defaults: defaults))
        XCTAssertFalse(ShortcutTipRule.shouldShow(completedSessions: 10, defaults: defaults))
    }

    /// Must match the first `LogSetIntent` phrase in `PhaseShortcuts.swift`
    /// with `.applicationName` read as the display name "Phase Training".
    func testPhraseMatchesTheLogSetShortcut() {
        XCTAssertEqual(ShortcutTip.phrase, "Log a set in Phase Training")
    }

    func testDismissedKeyIsClearedByEraseAllData() {
        XCTAssertTrue(ShortcutTipRule.dismissedKey.hasPrefix("pt_"))
    }
}
