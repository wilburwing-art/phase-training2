import XCTest
@testable import PhaseTraining

/// Cutting a filled session to the athlete's minutes: optional slots from the
/// end, then sets down to the floor, never a required slot.
final class SlotSessionFitTests: XCTestCase {

    private let db = CoachDatabase.shared
    private static let lengths = [30, 45, 60, 75]

    private func athlete(_ experience: ExperienceLevel, _ gear: Set<Equipment>, week: Int = 1) -> AthleteState {
        AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: experience,
            season: .offSeason, availableEquipmentSlugs: Equipment.allowedCoachDbSlugs(gear),
            sessionsPerWeek: 3, targetObjectiveDate: nil, weekNumber: week, recentMovementIDs: [],
            contraindicatedExerciseIDs: [], flaggedDemands: [],
            profile: DemographicProfile.from(TrainingMemory()))
    }

    private func filled(_ template: SessionTemplate, _ athlete: AthleteState) throws -> [SlotFiller.SlotResult] {
        guard case .filled(let results) = SlotFiller.fill(template, for: athlete) else {
            return try XCTUnwrap(nil, "\(template.id) did not fill")
        }
        return results
    }

    /// 2 minutes a set: 8 reps at 3 s, 15 s to set up, 81 s rest.
    private func slot(_ position: Int, _ kind: SlotKind, _ tier: SlotTier, sets: Int,
                      required: Bool = true) -> SessionTemplate.Slot {
        SessionTemplate.Slot(position: position, kind: kind, tier: tier, sets: sets, reps: 6...8,
                             restSeconds: 81, rpe: 7.5, isRequired: required, fallbackKinds: [])
    }

    /// Every template at 30, 45, 60 and 75 minutes: inside the time, every
    /// required slot there, template order kept, no sets added.
    func test_everyTemplate_fitsEachLength() throws {
        XCTAssertEqual(db.sessionTemplates().count, 32)
        for template in db.sessionTemplates() {
            let results = try filled(template, athlete(.intermediate, [.fullGym]))
            for minutes in Self.lengths {
                let rows = SlotSessionFit.fit(results, toMinutes: minutes)
                let label = "\(template.id) at \(minutes)"
                XCTAssertLessThanOrEqual(SlotSessionFit.estimatedMinutes(rows), Double(minutes), label)
                let positions = rows.map(\.result.slot.position)
                XCTAssertEqual(positions, positions.sorted(), label)
                XCTAssertTrue(Set(template.requiredSlots.map(\.position)).isSubset(of: positions), label)
                // Required slots take under 30 minutes, so no set is trimmed here.
                XCTAssertTrue(rows.allSatisfy { $0.sets == $0.result.slot.sets }, label)
            }
        }
    }

    /// A shorter session is part of the longer one: no new movement, no extra
    /// set. 15 and 20 minutes reach the set trim.
    func test_shorterSession_neverAddsAMovement() throws {
        let gears: [Set<Equipment>] = [[.fullGym], [.dumbbells], [.bands]]
        var dropped = 0, trimmed = 0
        for template in db.sessionTemplates() {
            for gear in gears {
                for experience in [ExperienceLevel.beginner, .advanced] {
                    let results = try filled(template, athlete(experience, gear, week: 2))
                    var longer = SlotSessionFit.fit(results, toMinutes: 75)
                    for minutes in [60, 45, 30, 20, 15] {
                        let rows = SlotSessionFit.fit(results, toMinutes: minutes)
                        for row in rows {
                            let before = try XCTUnwrap(longer.first { $0.result == row.result },
                                                       "\(template.id) at \(minutes) added a movement")
                            XCTAssertLessThanOrEqual(row.sets, before.sets, "\(template.id) at \(minutes)")
                            if row.sets < before.sets { trimmed += 1 }
                        }
                        dropped += longer.count - rows.count
                        longer = rows
                    }
                }
            }
        }
        XCTAssertGreaterThan(dropped, 0)
        XCTAssertGreaterThan(trimmed, 0)
    }

    func test_optionalSlots_dropFromTheEndBeforeAnySetIsTrimmed() {
        let slots = [slot(1, .squat, .lead, sets: 3), slot(2, .glute, .accessory, sets: 2, required: false),
                     slot(3, .calf, .accessory, sets: 2, required: false), slot(4, .core, .accessory, sets: 3)]
        func sets(_ minutes: Int) -> [Int: Int] { SlotSessionFit.setsByPosition(slots, toMinutes: minutes) }
        XCTAssertEqual(sets(20), [1: 3, 2: 2, 3: 2, 4: 3])
        XCTAssertEqual(sets(19), [1: 3, 2: 2, 4: 3])
        XCTAssertEqual(sets(15), [1: 3, 4: 3])
        XCTAssertEqual(sets(11), [1: 3, 4: 2])
    }

    /// Accessory, then main, then lead. Inside a tier the most sets first, the
    /// later slot on a tie. At the floor the session stays over.
    func test_setTrim_reachesTheLeadLastAndStopsAtTheFloor() {
        let slots = [slot(1, .squat, .lead, sets: 4), slot(2, .horizontalPush, .main, sets: 4),
                     slot(3, .horizontalPull, .main, sets: 3), slot(4, .core, .accessory, sets: 3)]
        // 14 sets at 2 minutes; each step below removes one set.
        let steps = [[4, 4, 3, 3], [4, 4, 3, 2], [4, 3, 3, 2], [4, 3, 2, 2], [4, 2, 2, 2], [3, 2, 2, 2], [2, 2, 2, 2]]
        for (cut, expected) in steps.enumerated() {
            let sets = SlotSessionFit.setsByPosition(slots, toMinutes: 2 * (14 - cut))
            XCTAssertEqual((1...4).map { sets[$0] }, expected, "\(14 - cut) sets")
        }
        XCTAssertEqual(SlotSessionFit.setsByPosition(slots, toMinutes: 10), [1: 2, 2: 2, 3: 2, 4: 2])
    }

    /// An optional slot nothing could fill uses no time, so it costs no other
    /// optional slot its place.
    func test_unfilledOptionalSlot_takesNoTime() throws {
        let template = SessionTemplate(id: "test", name: "Test", objective: .general, slots: [
            slot(1, .squat, .lead, sets: 3), slot(2, .calf, .accessory, sets: 2, required: false),
            slot(3, .glute, .accessory, sets: 2, required: false)])
        var results = try filled(template, athlete(.advanced, [.fullGym]))
        results[1] = SlotFiller.SlotResult(slot: template.slots[1], pools: [], movement: nil, topFactor: nil)
        let rows = SlotSessionFit.fit(results, toMinutes: 10)
        XCTAssertEqual(rows.map(\.result.slot.position), [1, 3])
        XCTAssertEqual(SlotSessionFit.estimatedMinutes(rows), 10)
    }
}
