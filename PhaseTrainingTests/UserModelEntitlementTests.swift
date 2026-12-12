// UserModelEntitlementTests — the belief page's Pro gate (user model 4.1).
// Parameterized on requirePro so both sides of the switch are asserted
// whatever the shipped `proRequired` value is.

import XCTest
@testable import PhaseTraining

final class UserModelEntitlementTests: XCTestCase {

    func test_held_open_sends_everyone_to_the_page() {
        XCTAssertEqual(UserModelEntitlement.destination(pro: false, requirePro: false), .page)
        XCTAssertEqual(UserModelEntitlement.destination(pro: true, requirePro: false), .page)
    }

    func test_gated_sends_non_subscribers_to_the_paywall() {
        XCTAssertEqual(UserModelEntitlement.destination(pro: false, requirePro: true), .paywall)
        XCTAssertEqual(UserModelEntitlement.destination(pro: true, requirePro: true), .page)
    }

    func test_proSatisfied_reads_the_shared_pro_mirror() {
        let suite = "user-model-entitlement-test"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        defer { d.removePersistentDomain(forName: suite) }

        XCTAssertTrue(UserModelEntitlement.proSatisfied(defaults: d, requirePro: false))
        XCTAssertFalse(UserModelEntitlement.proSatisfied(defaults: d, requirePro: true))
        d.set(true, forKey: CoachEntitlement.proKey)
        XCTAssertTrue(UserModelEntitlement.proSatisfied(defaults: d, requirePro: true))
    }

    /// Phase 0 "Paywall": the page flips with the support feature. Both
    /// ship free until App Store products exist; flipping one alone breaks
    /// this test.
    func test_switch_moves_with_support_and_ships_free() {
        XCTAssertFalse(UserModelEntitlement.proRequired,
                       "the belief page ships free until products exist; flip deliberately")
        XCTAssertEqual(UserModelEntitlement.proRequired, SupportEntitlement.proRequired)
    }
}
