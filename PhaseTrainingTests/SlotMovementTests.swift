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

    /// Every kind offers two movements, or names a fallback kind that does, on
    /// the same equipment at the same experience.
    func test_everyEquipmentCell_hasTwoOptionsOrAFallbackThatDoes() {
        let gear: [(name: String, owned: Set<Equipment>)] = [
            ("bodyweight", [.bodyweight]),
            ("dumbbells and bench", [.dumbbells, .bench]),
            ("bands", [.bands]),
            ("full gym", [.fullGym]),
        ]
        let required = db.requiredEquipmentSlugs(forExerciseIds: Set(db.slotMovements().map(\.exerciseId)))
        XCTAssertFalse(required.isEmpty)
        for (name, owned) in gear {
            let allowed = Equipment.allowedCoachDbSlugs(owned)
            for experience in ExperienceLevel.allCases {
                func options(_ kind: SlotKind) -> Int {
                    db.slotMovements(kind).filter {
                        $0.suits(experience)
                            && (allowed.isEmpty || (required[$0.exerciseId] ?? []).isSubset(of: allowed))
                    }.count
                }
                for kind in SlotKind.allCases where options(kind) < 2 {
                    XCTAssertTrue(db.slotFallbacks(kind).contains { options($0) >= 2 },
                                  "\(kind.rawValue) has \(options(kind)) for \(experience.rawValue) with \(name) and no fallback that fills it")
                }
            }
        }
    }

    /// Each of these once reached someone without the machine, bar or bench
    /// it needs, or was withheld from someone who had everything it needs.
    func test_equipmentTags_matchWhatTheLiftNeeds() {
        let ids: Set<Int> = [451, 543, 544, 930, 942, 947, 1126, 1160, 1161, 1162, 1165, 1167]
        let required = db.requiredEquipmentSlugs(forExerciseIds: ids)
        func offered(_ owned: Set<Equipment>) -> Set<Int> {
            let allowed = Equipment.allowedCoachDbSlugs(owned)
            return ids.filter { (required[$0] ?? []).isSubset(of: allowed) }
        }
        XCTAssertEqual(offered([.bodyweight]), [])
        XCTAssertEqual(offered([.bench]), [])
        XCTAssertEqual(offered([.dumbbells]), [1165])
        XCTAssertEqual(offered([.dumbbells, .bench]), [543, 544, 1165])
        XCTAssertEqual(offered([.kettlebell]), [1167])
        XCTAssertEqual(offered([.kettlebell, .bench]), [1162, 1167])
        XCTAssertEqual(offered([.barbell]), [1160])
        XCTAssertEqual(offered([.barbell, .bench]), [1126, 1160])
    }

    /// A door anchor counts as part of a band set, so a movement that pulls
    /// down from overhead needs the band alone and says where to anchor it.
    func test_bandsOnlyBeginner_getsEveryOverheadBandMovement() throws {
        let ids: Set<Int> = [1039, 1048, 1142]
        let required = db.requiredEquipmentSlugs(forExerciseIds: ids)
        let allowed = Equipment.allowedCoachDbSlugs([.bands])
        let offered = db.slotMovements().filter {
            ids.contains($0.exerciseId) && $0.suits(.beginner)
                && (required[$0.exerciseId] ?? []).isSubset(of: allowed)
        }
        XCTAssertEqual(Set(offered.map(\.exerciseId)), ids)
        XCTAssertEqual(offered.filter { $0.kind == .verticalPull }.count, 2)
        for id in ids {
            let cues = try XCTUnwrap(db.exercise(id: id)).cues
            XCTAssertTrue(cues.contains { $0.contains("door anchor") }, "exercise \(id) names no anchor: \(cues)")
        }
    }

    /// The cable face pull and Pallof press each have a band row, so a
    /// bands-only user gets both and a cables-only user keeps the cable rows.
    func test_faceAndPallof_reachBandsOnlyAndCablesOnlyBeginners() throws {
        let ids: Set<Int> = [24, 63, 1225, 1226]
        let required = db.requiredEquipmentSlugs(forExerciseIds: ids)
        func offered(_ owned: Set<Equipment>) -> Set<Int> {
            let allowed = Equipment.allowedCoachDbSlugs(owned)
            return Set(db.slotMovements().filter {
                ids.contains($0.exerciseId) && $0.suits(.beginner)
                    && (required[$0.exerciseId] ?? []).isSubset(of: allowed)
            }.map(\.exerciseId))
        }
        XCTAssertEqual(offered([.bands]), [1225, 1226])
        XCTAssertEqual(offered([.cableMachine]), [24, 63])
        XCTAssertEqual(Set(db.slotMovements(.rearDelt).map(\.exerciseId)).intersection(ids), [24, 1225])
        XCTAssertEqual(Set(db.slotMovements(.core).map(\.exerciseId)).intersection(ids), [63, 1226])
        for id in [1225, 1226] {
            let cues = try XCTUnwrap(db.exercise(id: id)).cues
            XCTAssertTrue(cues.first?.contains("door anchor") == true, "exercise \(id) names no anchor first: \(cues)")
        }
    }

    /// The cable wood chop has a band row on the core slot, so a bands-only
    /// beginner is offered a chop and a cables-only beginner keeps 115.
    func test_woodChop_reachesBandsOnlyAndCablesOnlyBeginners() throws {
        let ids: Set<Int> = [115, 1227]
        let required = db.requiredEquipmentSlugs(forExerciseIds: ids)
        func offered(_ owned: Set<Equipment>) -> Set<Int> {
            let allowed = Equipment.allowedCoachDbSlugs(owned)
            return Set(db.slotMovements(.core).filter {
                ids.contains($0.exerciseId) && $0.suits(.beginner)
                    && (required[$0.exerciseId] ?? []).isSubset(of: allowed)
            }.map(\.exerciseId))
        }
        XCTAssertEqual(offered([.bands]), [1227])
        XCTAssertEqual(offered([.cableMachine]), [115])
        let band = try XCTUnwrap(db.exercise(id: 1227))
        XCTAssertTrue(band.cues.first?.contains("door anchor") == true, "1227 names no anchor first: \(band.cues)")
    }

    func test_retaggedMovementsAreOnTheList() {
        func ids(_ kind: SlotKind) -> Set<Int> { Set(db.slotMovements(kind).map(\.exerciseId)) }
        XCTAssertTrue(ids(.horizontalPull).contains(930))
        XCTAssertTrue(ids(.calf).contains(942))
        XCTAssertTrue(ids(.biceps).contains(947))
        XCTAssertTrue(ids(.singleLeg).isSuperset(of: [1160, 1162]))
        XCTAssertTrue(ids(.hinge).contains(1170))
    }

    func test_fallbacksKeepTheirOrder() {
        XCTAssertEqual(db.slotFallbacks(.biceps), [.verticalPull, .horizontalPull])
        XCTAssertEqual(db.slotFallbacks(.horizontalPush), [])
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
        XCTAssertTrue(deadlift.suits(.intermediate))
        XCTAssertTrue(deadlift.suits(.advanced))

        let deficit = try XCTUnwrap(db.slotMovements(.hinge).first { $0.slug == "deficit-deadlift" })
        XCTAssertEqual(deficit.tier, .main)
        XCTAssertFalse(deficit.suits(.beginner))
        XCTAssertFalse(deficit.suits(.intermediate))
        XCTAssertTrue(deficit.suits(.advanced))
    }
}
