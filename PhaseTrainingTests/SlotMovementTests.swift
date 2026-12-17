import SQLite3
import XCTest
@testable import PhaseTraining

/// The vetted movement list a generated session picks from.
final class SlotMovementTests: XCTestCase {

    private let db = CoachDatabase.shared

    func test_everyRowDecodes() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "coach", ofType: "db"))
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        defer { sqlite3_close(handle) }
        var stmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM slot_movements", -1, &stmt, nil), SQLITE_OK)
        defer { sqlite3_finalize(stmt) }
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_ROW)
        let stored = Int(sqlite3_column_int(stmt, 0))
        XCTAssertGreaterThan(stored, 0)
        XCTAssertEqual(db.slotMovements().count, stored, "a kind, tier or experience token is unknown to the app")
    }

    /// A full gym filters nothing by equipment, so experience is the only gate.
    func test_fullGym_fillsEveryKindAtEveryExperience() {
        XCTAssertTrue(Equipment.allowedCoachDbSlugs([.fullGym]).isEmpty)
        for experience in ExperienceLevel.allCases {
            for kind in SlotKind.allCases {
                XCTAssertFalse(db.slotMovements(kind).filter { $0.suits(experience) }.isEmpty,
                               "\(kind.rawValue) has nothing for \(experience.rawValue)")
            }
        }
    }

    /// The compound slots a session is built around need more than an
    /// accessory, even for a beginner.
    func test_fullGym_compoundKindsHaveALeadOrMainForABeginner() {
        let compound: [SlotKind] = [.squat, .hinge, .horizontalPush, .inclinePush, .horizontalPull,
                                    .verticalPush, .verticalPull, .singleLeg, .glute, .carry]
        for kind in compound {
            XCTAssertTrue(db.slotMovements(kind).contains { $0.tier != .accessory && $0.suits(.beginner) },
                          "\(kind.rawValue) has no lead or main for a beginner")
        }
    }

    func test_noEliteMovementAndNoDrill() {
        let ids = Set(db.slotMovements().map(\.exerciseId))
        let difficulty = db.exerciseDifficulty(forIds: ids)
        let meta = db.exerciseLoggingMeta(forExerciseIds: ids)
        XCTAssertEqual(difficulty.count, ids.count)
        for id in ids {
            XCTAssertNotEqual(difficulty[id], "elite", "exercise \(id)")
            XCTAssertEqual(meta[id]?.modality, "strength", "exercise \(id)")
        }
    }

    func test_suits_gatesByExperience() throws {
        let deadlift = try XCTUnwrap(db.slotMovements(.hinge).first { $0.slug == "conventional-deadlift" })
        XCTAssertEqual(deadlift.tier, .lead)
        XCTAssertFalse(deadlift.suits(.beginner))
        XCTAssertFalse(deadlift.suits(.intermediate))
        XCTAssertTrue(deadlift.suits(.advanced))
    }
}
