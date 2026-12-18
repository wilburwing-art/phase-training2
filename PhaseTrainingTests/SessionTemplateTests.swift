import SQLite3
import XCTest
@testable import PhaseTraining

/// The session templates a generated workout is built from.
final class SessionTemplateTests: XCTestCase {

    private let db = CoachDatabase.shared

    private func storedCount(_ table: String) throws -> Int {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "coach", ofType: "db"))
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        defer { sqlite3_close(handle) }
        var stmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM \(table)", -1, &stmt, nil), SQLITE_OK)
        defer { sqlite3_finalize(stmt) }
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_ROW)
        return Int(sqlite3_column_int(stmt, 0))
    }

    func test_everyRowDecodes() throws {
        let templates = db.sessionTemplates()
        let storedTemplates = try storedCount("session_templates")
        let storedSlots = try storedCount("session_template_slots")
        XCTAssertGreaterThan(storedTemplates, 0)
        XCTAssertEqual(templates.count, storedTemplates, "an objective token is unknown to the app")
        XCTAssertEqual(templates.reduce(0) { $0 + $1.slots.count }, storedSlots,
                       "a kind, tier or fallback token is unknown to the app")
        XCTAssertEqual(templates.map(\.id), templates.map(\.id).sorted())
        for template in templates {
            XCTAssertEqual(template.slots.map(\.position), Array(1...template.slots.count), template.id)
        }
    }

    func test_fullBodyA_holdsItsSixSlotsInOrder() throws {
        let template = try XCTUnwrap(db.sessionTemplate(id: "full-body-a-general"))
        XCTAssertEqual(template.name, "Full body A")
        XCTAssertEqual(template.objective, .general)
        typealias Slot = SessionTemplate.Slot
        XCTAssertEqual(template.slots, [
            Slot(position: 1, kind: .squat, tier: .lead, sets: 3, reps: 6...8, restSeconds: 150,
                 rpe: 7.5, isRequired: true, fallbackKinds: [.singleLeg]),
            Slot(position: 2, kind: .horizontalPush, tier: .main, sets: 3, reps: 8...10, restSeconds: 120,
                 rpe: 7.5, isRequired: true, fallbackKinds: [.inclinePush]),
            Slot(position: 3, kind: .horizontalPull, tier: .main, sets: 3, reps: 8...10, restSeconds: 120,
                 rpe: 7.5, isRequired: true, fallbackKinds: [.verticalPull]),
            Slot(position: 4, kind: .hamstringIsolation, tier: .accessory, sets: 2, reps: 10...12, restSeconds: 90,
                 rpe: 8, isRequired: false, fallbackKinds: [.hinge]),
            Slot(position: 5, kind: .lateralDelt, tier: .accessory, sets: 2, reps: 12...15, restSeconds: 60,
                 rpe: 8, isRequired: false, fallbackKinds: []),
            Slot(position: 6, kind: .core, tier: .accessory, sets: 2, reps: 10...15, restSeconds: 60,
                 rpe: 7, isRequired: false, fallbackKinds: []),
        ])
    }

    func test_unknownId_isNil() {
        XCTAssertNil(db.sessionTemplate(id: "no-such-template"))
    }

    /// build_db.py refuses a slot no beginner can fill; this is the same check
    /// through the app's own tier table.
    func test_everySlot_hasABeginnerMovementAtAnAcceptedTier() {
        for template in db.sessionTemplates() {
            for slot in template.slots {
                let accepted = slot.tier.acceptedMovementTiers
                XCTAssertTrue(db.slotMovements(slot.kind).contains { accepted.contains($0.tier) && $0.suits(.beginner) },
                              "\(template.id) slot \(slot.position) (\(slot.kind.rawValue)) has no beginner movement")
            }
        }
    }

    func test_acceptedMovementTiers() {
        XCTAssertTrue(SlotTier.lead.acceptedMovementTiers.contains(.main))
        XCTAssertFalse(SlotTier.lead.acceptedMovementTiers.contains(.accessory))
        XCTAssertFalse(SlotTier.accessory.acceptedMovementTiers.contains(.lead))
        XCTAssertEqual(Set(SlotTier.main.acceptedMovementTiers), [.lead, .main])
        XCTAssertEqual(Set(SlotTier.accessory.acceptedMovementTiers), [.main, .accessory])
    }
}
