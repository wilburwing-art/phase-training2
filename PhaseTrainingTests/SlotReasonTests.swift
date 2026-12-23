import XCTest
@testable import PhaseTraining

/// The line on a generated row's detail that says why the movement is there.
final class SlotReasonTests: XCTestCase {

    private let db = CoachDatabase.shared

    private func athlete(week: Int = 1, blocked: Set<String> = [], eased: Set<String> = [],
                         affinities: [String: Int] = [:], injured: Set<Int> = []) -> AthleteState {
        var state = AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: .advanced,
            season: .offSeason, availableEquipmentSlugs: Equipment.allowedCoachDbSlugs([.fullGym]),
            sessionsPerWeek: 3, targetObjectiveDate: nil, weekNumber: week, recentMovementIDs: [],
            contraindicatedExerciseIDs: injured, flaggedDemands: [],
            profile: DemographicProfile.from(TrainingMemory()))
        state.blockedBuckets = blocked
        state.easedBuckets = eased
        state.exerciseAffinities = affinities
        return state
    }

    private struct DidNotFill: Error { let templateId: String }

    private func rows(_ template: SessionTemplate, for athlete: AthleteState) throws -> [SlotSessionFit.Row] {
        guard case .built(let rows) = SlotSessionDay.build(template, for: athlete, minutes: 75)
        else { throw DidNotFill(templateId: template.id) }
        return rows
    }

    // MARK: - Wording

    func test_everyKindAndFactor_readsAsOneDistinctLine() {
        for isLead in [true, false] {
            for isHeld in [true, false] {
                var seen: Set<String> = []
                for kind in SlotKind.allCases {
                    for factor in SlotScore.Factor.allCases {
                        let text = SlotReason(kind: kind, factor: factor, isLead: isLead, isHeld: isHeld).text
                        XCTAssertTrue(seen.insert(text).inserted, "repeated: \(text)")
                        XCTAssertTrue(text.hasSuffix("."), text)
                        XCTAssertFalse(text.contains("\n"), text)
                        XCTAssertFalse(text.contains(kind.rawValue) && kind.rawValue.contains("-")
                                       && kind != .singleLeg, "database token in: \(text)")
                        XCTAssertEqual(text.first?.isUppercase, true, text)
                        XCTAssertEqual(text.hasPrefix("Main "), isLead, text)
                        XCTAssertEqual(text.contains("held for this block"), isHeld, text)
                    }
                }
                XCTAssertEqual(seen.count, SlotKind.allCases.count * SlotScore.Factor.allCases.count)
            }
        }
    }

    func test_wording() {
        XCTAssertEqual(SlotReason(kind: .squat, factor: .objective, isLead: true, isHeld: true).text,
                       "Main squat for today, held for this block so you can track it.")
        XCTAssertEqual(SlotReason(kind: .biceps, factor: .variety, isLead: false, isHeld: false).text,
                       "Biceps work for today, picked for a change from recent sessions.")
    }

    // MARK: - From a built session

    func test_shippedTemplates_giveEveryRowAReason() throws {
        let templates = db.sessionTemplates()
        XCTAssertFalse(templates.isEmpty)
        for template in templates {
            for row in try rows(template, for: athlete()) {
                let reason = try XCTUnwrap(SlotReason(row.result), template.id)
                XCTAssertEqual(reason.kind, row.result.movement?.kind)
                XCTAssertEqual(reason.isLead, row.result.slot.tier == .lead)
                XCTAssertEqual(reason.isHeld, row.result.slot.tier != .accessory)
            }
        }
    }

    /// Soreness swapped the held lift for one day, so it is not held.
    func test_standInForABlockedMuscle_isNotCalledHeld() throws {
        var standIns = 0
        for template in db.sessionTemplates() {
            let usual = try rows(template, for: athlete())
            guard let lead = usual.first, let id = lead.result.movement?.exerciseId else { continue }
            let blocked = WorkoutGenerator.primaryMuscleBuckets(exerciseId: id)
            guard case .built(let sore) = SlotSessionDay.build(template, for: athlete(blocked: blocked), minutes: 75)
            else { continue }
            for row in sore {
                let before = usual.first { $0.result.slot.position == row.result.slot.position }
                let reason = try XCTUnwrap(SlotReason(row.result))
                if before?.result.movement == row.result.movement {
                    XCTAssertEqual(reason.isHeld, SlotScore.isHeld(row.result.slot))
                } else {
                    standIns += 1
                    XCTAssertFalse(reason.isHeld)
                }
            }
        }
        XCTAssertGreaterThan(standIns, 0)
    }

    /// Nothing is sore, recent, liked or disliked here, so a line that says so
    /// would be false. Pools of three let the seed land on a movement that is
    /// behind the others on the objective and on experience.
    func test_plainAthlete_isNeverToldAboutSorenessTasteOrVariety() throws {
        var fills = 0
        for kind in SlotKind.allCases {
            let ids = db.slotMovements(kind).map(\.exerciseId)
            let slot = SessionTemplate.Slot(position: 1, kind: kind, tier: .accessory, sets: 3, reps: 8...10,
                                            restSeconds: 90, rpe: 7.5, isRequired: true, fallbackKinds: [])
            for start in stride(from: 0, to: ids.count, by: 3) {
                let pool = Set(ids.dropFirst(start).prefix(3))
                for objective in TemplateObjective.allCases {
                    let context = SlotScore.Context(slot: slot, objective: objective, templateId: "test")
                    for week in 1...3 {
                        let result = SlotFiller.fill(
                            context, for: athlete(week: week, injured: Set(ids).subtracting(pool)))
                        guard let factor = SlotReason(result)?.factor else { continue }
                        fills += 1
                        XCTAssertTrue([.objective, .experience].contains(factor),
                                      "\(kind) \(objective) \(result.movement?.slug ?? ""): \(factor)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(fills, 0)
    }

    // MARK: - Storage and lookup

    private func row(_ id: Int, _ name: String, reason: SlotReason?) -> GeneratedExercise {
        GeneratedExercise(id: "slot-\(id)", exerciseId: id, name: name, isCompound: true,
                          sets: 3, reps: "8-10", restSeconds: 90, slotReason: reason)
    }

    func test_reasonSurvivesSaving_andOlderRowsHaveNone() throws {
        let reason = SlotReason(kind: .hinge, factor: .experience, isLead: true, isHeld: true)
        let saved = try JSONEncoder().encode(row(1, "Deadlift", reason: reason))
        XCTAssertEqual(try JSONDecoder().decode(GeneratedExercise.self, from: saved).slotReason, reason)
        var cut = row(1, "Deadlift", reason: reason)
        cut.uncutSets = 5
        XCTAssertEqual(try JSONDecoder().decode(GeneratedExercise.self, from: JSONEncoder().encode(cut)).uncutSets, 5)

        let old = try JSONEncoder().encode(row(1, "Deadlift", reason: nil))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("slotReason"))
        XCTAssertNil(try JSONDecoder().decode(GeneratedExercise.self, from: old).slotReason)
    }

    func test_swappedRow_losesItsReason_andAnAdjustedRowKeepsIt() {
        let reason = SlotReason(kind: .horizontalPush, factor: .objective, isLead: true, isHeld: true)
        let workout = GeneratedWorkout(title: "T", summary: "", exercises: [row(1, "Bench Press", reason: reason)],
                                       estimatedMinutes: 30, provenance: "")
        XCTAssertEqual(workout.slotReason(forExerciseId: 1), reason)
        XCTAssertNil(workout.slotReason(forExerciseId: 2))

        func apply(_ change: WorkoutChange) -> GeneratedWorkout {
            WorkoutDiffBuilder.diff(
                for: CoachWorkoutProposal(dateString: "2026-12-22", changes: [change], reasoning: "test"),
                workout: workout).after
        }
        XCTAssertNil(apply(WorkoutChange(op: "swap", fromName: "Bench Press", toName: "Floor Press"))
            .exercises[0].slotReason)
        XCTAssertEqual(apply(WorkoutChange(op: "adjust", exerciseName: "Bench Press", sets: 2))
            .exercises[0].slotReason, reason)
    }
}
