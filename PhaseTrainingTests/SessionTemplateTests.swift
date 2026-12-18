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

    func test_fullBodyA_general_holdsItsSevenSlotsInOrder() throws {
        let template = try XCTUnwrap(db.sessionTemplate(id: "full-body-a-general"))
        XCTAssertEqual(template.name, "Full body A")
        XCTAssertEqual(template.objective, .general)
        typealias Slot = SessionTemplate.Slot
        XCTAssertEqual(template.slots, [
            Slot(position: 1, kind: .squat, tier: .lead, sets: 3, reps: 6...8, restSeconds: 150,
                 rpe: 7.5, isRequired: true, fallbackKinds: [.singleLeg]),
            Slot(position: 2, kind: .inclinePush, tier: .main, sets: 3, reps: 8...10, restSeconds: 120,
                 rpe: 7.5, isRequired: true, fallbackKinds: [.horizontalPush]),
            Slot(position: 3, kind: .horizontalPull, tier: .main, sets: 3, reps: 8...10, restSeconds: 120,
                 rpe: 7.5, isRequired: true, fallbackKinds: [.verticalPull]),
            Slot(position: 4, kind: .hamstringIsolation, tier: .accessory, sets: 2, reps: 10...12, restSeconds: 90,
                 rpe: 8, isRequired: false, fallbackKinds: [.hinge]),
            Slot(position: 5, kind: .lateralDelt, tier: .accessory, sets: 2, reps: 12...15, restSeconds: 60,
                 rpe: 8, isRequired: false, fallbackKinds: []),
            Slot(position: 6, kind: .calf, tier: .accessory, sets: 2, reps: 12...15, restSeconds: 60,
                 rpe: 8, isRequired: false, fallbackKinds: []),
            Slot(position: 7, kind: .core, tier: .accessory, sets: 2, reps: 10...15, restSeconds: 45,
                 rpe: 7, isRequired: true, fallbackKinds: []),
        ])
    }

    // MARK: - Full body and upper/lower (item 2.2)

    private static let bases = ["full-body-a", "full-body-b", "full-body-c",
                                "upper-a", "upper-b", "lower-a", "lower-b"]

    /// The spec's week table (PLAN-workout-generator.md, Templates in the
    /// first release). 1 and 2 days take the first one or two full body
    /// templates; 2.4 builds the chooser.
    private static let splits: [Int: [String]] = [
        3: ["full-body-a", "full-body-b", "full-body-c"],
        4: ["upper-a", "lower-a", "upper-b", "lower-b"],
        5: ["upper-a", "lower-a", "upper-b", "lower-b", "full-body-c"],
        6: ["upper-a", "lower-a", "upper-b", "lower-b", "upper-a", "lower-a"],
    ]

    private func template(_ base: String, _ objective: TemplateObjective) throws -> SessionTemplate {
        try XCTUnwrap(db.sessionTemplate(id: "\(base)-\(objective.rawValue)"), "\(base)-\(objective.rawValue)")
    }

    func test_everyBaseComesInAllThreeObjectives() throws {
        for base in Self.bases {
            let names = Set(try TemplateObjective.allCases.map { try template(base, $0).name })
            XCTAssertEqual(names.count, 1, "\(base) changes its name across objectives")
            for objective in TemplateObjective.allCases {
                XCTAssertEqual(try template(base, objective).objective, objective)
            }
        }
    }

    func test_requiredSlotsFitThirtyMinutes_wholeTemplateFitsSeventyFive() throws {
        for base in Self.bases {
            for objective in TemplateObjective.allCases {
                let t = try template(base, objective)
                XCTAssertLessThanOrEqual(t.estimatedMinutes(t.requiredSlots), 30, "\(t.id) required slots")
                XCTAssertLessThanOrEqual(t.estimatedMinutes(), 75, t.id)
            }
        }
    }

    /// Cutting to time drops optional slots from the end, so trunk work has to
    /// be required to survive a short session.
    func test_everyTemplateKeepsARequiredCoreOrCarrySlot() throws {
        for base in Self.bases {
            for objective in TemplateObjective.allCases {
                let t = try template(base, objective)
                XCTAssertTrue(t.requiredSlots.contains { $0.kind == .core || $0.kind == .carry }, t.id)
            }
        }
    }

    func test_upperDaysTrainNoLegs_lowerDaysNoUpperPressOrPull() throws {
        let legs: Set<SlotKind> = [.squat, .hinge, .singleLeg, .hamstringIsolation, .quadIsolation, .glute, .calf]
        let upper: Set<SlotKind> = [.horizontalPush, .inclinePush, .verticalPush, .horizontalPull, .verticalPull,
                                    .lateralDelt, .rearDelt, .biceps, .triceps]
        for objective in TemplateObjective.allCases {
            for base in ["upper-a", "upper-b"] {
                let t = try template(base, objective)
                XCTAssertTrue(t.slots.allSatisfy { !legs.contains($0.kind) }, t.id)
            }
            for base in ["lower-a", "lower-b"] {
                let t = try template(base, objective)
                XCTAssertTrue(t.slots.allSatisfy { !upper.contains($0.kind) }, t.id)
            }
        }
    }

    /// Optional slots dropped from the end until the session fits, the first
    /// step of 3.3's fit to time.
    private func fitted(_ t: SessionTemplate, toMinutes minutes: Double) -> [SessionTemplate.Slot] {
        var slots = t.slots
        while t.estimatedMinutes(slots) > minutes, let last = slots.lastIndex(where: { !$0.isRequired }) {
            slots.remove(at: last)
        }
        return slots
    }

    /// Mean credit per bucket of one hard set from a slot, over the movements
    /// an intermediate can be given there. Selection (3.2) is not built yet,
    /// so every eligible movement weighs the same.
    private func credit(_ slot: SessionTemplate.Slot) -> [MuscleBucket: Double] {
        let movements = db.slotMovements(slot.kind)
            .filter { slot.tier.acceptedMovementTiers.contains($0.tier) && $0.suits(.intermediate) }
            .compactMap { SetLedger.movement(id: $0.exerciseId) }
        guard !movements.isEmpty else { return [:] }
        var total: [MuscleBucket: Double] = [:]
        for movement in movements {
            for (bucket, value) in SetLedger.credit(of: movement) { total[bucket, default: 0] += value }
        }
        return total.mapValues { $0 / Double(movements.count) }
    }

    private func weeklySets(days: Int, _ objective: TemplateObjective) throws -> [MuscleBucket: Double] {
        var total: [MuscleBucket: Double] = [:]
        for base in try XCTUnwrap(Self.splits[days]) {
            for slot in fitted(try template(base, objective), toMinutes: 60) {
                for (bucket, value) in credit(slot) { total[bucket, default: 0] += value * Double(slot.sets) }
            }
        }
        return total
    }

    private func emphasis(_ objective: TemplateObjective) -> WeeklySetBands.Emphasis {
        switch objective {
        case .strength: return .strength
        case .size:     return .size
        case .general:  return .general
        }
    }

    /// Three full body days at 60 minutes sit inside every 1.6 band.
    func test_threeDaySplit_isInsideTheBandsAtSixtyMinutes() throws {
        for objective in TemplateObjective.allCases {
            let week = try weeklySets(days: 3, objective)
            for bucket in MuscleBucket.allCases {
                let band = WeeklySetBands.band(bucket, emphasis(objective), experience: .intermediate)
                let sets = week[bucket] ?? 0
                XCTAssertTrue(band.contains(sets),
                              "3 days \(objective.rawValue) \(bucket.rawValue): \(sets) outside \(band)")
            }
        }
    }

    /// Every split reaches every floor at 60 minutes. Ceilings for 4 to 6 days
    /// are not checked here: those weeks pass them with required slots alone
    /// (Phase 0, weekly ceilings past three lift days). The excess prints.
    func test_everySplit_reachesTheFloorsAtSixtyMinutes() throws {
        for days in Self.splits.keys.sorted() {
            for objective in TemplateObjective.allCases {
                let week = try weeklySets(days: days, objective)
                var over: [String] = []
                for bucket in MuscleBucket.allCases {
                    let band = WeeklySetBands.band(bucket, emphasis(objective), experience: .intermediate)
                    let sets = week[bucket] ?? 0
                    XCTAssertGreaterThanOrEqual(sets, band.lowerBound,
                                                "\(days) days \(objective.rawValue) \(bucket.rawValue) under its floor")
                    if sets > band.upperBound {
                        over.append("\(bucket.rawValue) \(String(format: "%.1f", sets))/\(Int(band.upperBound))")
                    }
                }
                if !over.isEmpty { print("SET_BANDS \(days)d \(objective.rawValue) over: \(over.joined(separator: ", "))") }
            }
        }
    }

    // MARK: - Complement templates (item 2.3)

    /// The complement demand each slot kind trains, for checking a template
    /// against `ComplementFocus.demandWeights`.
    private static let complementDemand: [SlotKind: Demand] = [
        .horizontalPush: .upperPush, .inclinePush: .upperPush, .verticalPush: .upperPush, .lateralDelt: .upperPush,
        .horizontalPull: .upperPull, .verticalPull: .upperPull, .rearDelt: .upperPull,
        .biceps: .arms, .triceps: .arms,
        .core: .core, .carry: .core,
        .squat: .legStrength, .hinge: .legStrength, .singleLeg: .legStrength, .hamstringIsolation: .legStrength,
        .quadIsolation: .legStrength, .glute: .legStrength, .calf: .legStrength,
    ]

    func test_everyComplementFocus_hasATemplateUnderItsTitle() throws {
        for focus in ComplementFocus.allCases {
            let t = try XCTUnwrap(db.sessionTemplate(id: focus.templateId), focus.rawValue)
            XCTAssertEqual(t.name, focus.title, t.id)
            XCTAssertEqual(t.objective, .general, t.id)
            XCTAssertLessThanOrEqual(t.estimatedMinutes(t.requiredSlots), 30, "\(t.id) required slots")
            XCTAssertLessThanOrEqual(t.estimatedMinutes(), 75, t.id)
        }
        XCTAssertEqual(ComplementFocus.upperBody.templateId, "complement-upper-body-general")
        XCTAssertEqual(db.sessionTemplates().filter { $0.id.hasPrefix("complement-") }.count,
                       ComplementFocus.allCases.count)
    }

    /// Leg slots only where the focus trains legs today (a `legStrength`
    /// weight): a skier's complement day never turns into leg work.
    func test_legSlots_onlyInFocusesThatTrainLegs() throws {
        for focus in ComplementFocus.allCases {
            let t = try XCTUnwrap(db.sessionTemplate(id: focus.templateId))
            let hasLegs = t.slots.contains { Self.complementDemand[$0.kind] == .legStrength }
            XCTAssertEqual(hasLegs, (focus.demandWeights[.legStrength] ?? 0) > 0, t.id)
        }
    }

    /// Sets per demand follow the focus's weights: every weighted demand has a
    /// slot, no other demand does, and a heavier weight gets more sets.
    func test_complementSets_followTheFocusWeights() throws {
        for focus in ComplementFocus.allCases {
            let t = try XCTUnwrap(db.sessionTemplate(id: focus.templateId))
            var sets: [Demand: Int] = [:]
            for slot in t.slots {
                let demand = try XCTUnwrap(Self.complementDemand[slot.kind], "\(t.id) \(slot.kind.rawValue)")
                sets[demand, default: 0] += slot.sets
            }
            let weights = focus.demandWeights.filter { $0.value > 0 }
            XCTAssertEqual(Set(sets.keys), Set(weights.keys), t.id)
            for (a, wa) in weights {
                for (b, wb) in weights where wa > wb {
                    XCTAssertGreaterThan(sets[a] ?? 0, sets[b] ?? 0,
                                         "\(t.id): \(a.rawValue) weighs more than \(b.rawValue) but has no more sets")
                }
            }
        }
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
