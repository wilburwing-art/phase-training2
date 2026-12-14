// TrainingMemoryDecodeTests.swift — the decode fallback for `equipment`
// matches the stored default, so an old or newer save keeps a gym week.

import XCTest
@testable import PhaseTraining

final class TrainingMemoryDecodeTests: XCTestCase {

    private func decode(_ json: String) throws -> TrainingMemory {
        try JSONDecoder().decode(TrainingMemory.self, from: Data(json.utf8))
    }

    func test_missingEquipmentKey_decodesToFullGym() throws {
        let m = try decode(#"{"schemaVersion": 7, "sports": [], "defaultSeason": "off_season"}"#)
        XCTAssertEqual(m.equipment, [.fullGym])
        XCTAssertEqual(m.equipment, TrainingMemory().equipment)
    }

    func test_unknownEquipmentCase_isDropped_knownCasesKept() throws {
        let m = try decode(#"{"schemaVersion": 7, "sports": [], "equipment": ["dumbbells", "sled_from_the_future", "barbell"]}"#)
        XCTAssertEqual(m.equipment, [.dumbbells, .barbell])
    }

    func test_onlyUnknownEquipmentCases_decodeToFullGym() throws {
        let m = try decode(#"{"schemaVersion": 7, "sports": [], "equipment": ["sled_from_the_future"]}"#)
        XCTAssertEqual(m.equipment, [.fullGym])
    }

    func test_bodyweightChoice_survivesRoundTrip() throws {
        var m = TrainingMemory()
        m.equipment = [.bodyweight]
        let back = try JSONDecoder().decode(TrainingMemory.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back.equipment, [.bodyweight])
    }
}
