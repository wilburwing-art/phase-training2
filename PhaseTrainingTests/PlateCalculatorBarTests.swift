// PlateCalculatorBarTests.swift: the plate calculator keeps one bar per unit.

import XCTest
@testable import PhaseTraining

final class PlateCalculatorBarTests: XCTestCase {

    private let suite = "PlateCalculatorBarTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func test_savedKgBar_openedInLb_usesLbDefault() {
        PlateBar.save("20", imperial: false, defaults: defaults)
        XCTAssertEqual(PlateBar.text(imperial: true, defaults: defaults), "45")
    }

    func test_savedLbBar_openedInKg_usesKgDefault() {
        PlateBar.save("45", imperial: true, defaults: defaults)
        XCTAssertEqual(PlateBar.text(imperial: false, defaults: defaults), "20")
    }

    func test_eachUnitKeepsItsOwnSavedBar() {
        PlateBar.save("55", imperial: true, defaults: defaults)
        PlateBar.save("15", imperial: false, defaults: defaults)
        XCTAssertEqual(PlateBar.text(imperial: true, defaults: defaults), "55")
        XCTAssertEqual(PlateBar.text(imperial: false, defaults: defaults), "15")
    }

    func test_legacyBar_movesToTheLiftersUnit() {
        defaults.set("15", forKey: PlateBar.legacyKey)
        PlateBar.migrateLegacy(lifterImperial: false, defaults: defaults)
        XCTAssertEqual(PlateBar.text(imperial: false, defaults: defaults), "15")
        XCTAssertNil(defaults.string(forKey: PlateBar.lbKey))
        XCTAssertNil(defaults.string(forKey: PlateBar.legacyKey))
    }

    func test_legacyBar_neverReplacesASavedBar() {
        defaults.set("45", forKey: PlateBar.legacyKey)
        defaults.set("55", forKey: PlateBar.lbKey)
        PlateBar.migrateLegacy(lifterImperial: true, defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: PlateBar.lbKey), "55")
        XCTAssertNil(defaults.string(forKey: PlateBar.legacyKey))
    }
}
