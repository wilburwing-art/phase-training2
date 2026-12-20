import XCTest
@testable import PhaseTraining

/// The hard filters that decide which vetted movements a slot may use.
final class SlotFillerTests: XCTestCase {

    private let db = CoachDatabase.shared

    /// An advanced lifter in a full gym with nothing to avoid, so a test that
    /// sets one limit sees the drops of one filter.
    private func athlete(experience: ExperienceLevel = .advanced, gear: Set<Equipment> = [.fullGym],
                         injured: Set<Int> = [], dislikes: [String] = [],
                         blocked: Set<String> = []) -> AthleteState {
        var state = AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: experience,
            season: .offSeason, availableEquipmentSlugs: Equipment.allowedCoachDbSlugs(gear),
            sessionsPerWeek: 3, targetObjectiveDate: nil, weekNumber: 1, recentMovementIDs: [],
            contraindicatedExerciseIDs: injured, flaggedDemands: [],
            profile: DemographicProfile.from(TrainingMemory()))
        state.dislikedNameKeywords = AthleteState.dislikedKeywords(dislikes)
        state.blockedBuckets = blocked
        return state
    }

    private func slot(_ kind: SlotKind, _ tier: SlotTier = .main, position: Int = 1,
                      required: Bool = true, fallbacks: [SlotKind] = []) -> SessionTemplate.Slot {
        SessionTemplate.Slot(position: position, kind: kind, tier: tier, sets: 3, reps: 8...10,
                             restSeconds: 90, rpe: 7.5, isRequired: required, fallbackKinds: fallbacks)
    }

    private func template(_ slots: [SessionTemplate.Slot]) -> SessionTemplate {
        SessionTemplate(id: "test", name: "Test", objective: .general, slots: slots)
    }

    private func ids(_ kind: SlotKind, where keep: (SlotMovement) -> Bool = { _ in true }) -> Set<Int> {
        Set(db.slotMovements(kind).filter(keep).map(\.exerciseId))
    }

    /// Exactly `expected` is dropped, all of it by `filter`, and the rest stays.
    private func assertDrops(_ pool: SlotFiller.Pool, _ expected: Set<Int>, by filter: SlotFiller.Filter,
                             line: UInt = #line) {
        XCTAssertFalse(expected.isEmpty, "nothing to drop, so the case proves nothing", line: line)
        XCTAssertEqual(Set(pool.dropped.map(\.exerciseId)), expected, line: line)
        XCTAssertEqual(Set(pool.dropped.map(\.filter)), [filter], line: line)
        XCTAssertEqual(Set(pool.candidates.map(\.exerciseId)), ids(pool.kind).subtracting(expected), line: line)
    }

    // MARK: - One case per filter

    func test_noLimits_dropsNothing() {
        for kind in SlotKind.allCases {
            let pool = SlotFiller.pool(kind, for: athlete())
            XCTAssertEqual(pool.dropped, [], kind.rawValue)
            XCTAssertEqual(pool.candidates, db.slotMovements(kind), kind.rawValue)
        }
    }

    func test_injury_dropsContraindicated() throws {
        let hurt = try XCTUnwrap(ids(.squat).min())
        assertDrops(SlotFiller.pool(.squat, for: athlete(injured: [hurt])), [hurt], by: .injury)
    }

    func test_disliked_dropsByNameFragment() {
        let deadlifts = ids(.hinge) { self.db.exercise(id: $0.exerciseId)?.name.lowercased().contains("deadlift") == true }
        assertDrops(SlotFiller.pool(.hinge, for: athlete(dislikes: [" Deadlift "])), deadlifts, by: .disliked)
    }

    func test_experience_dropsTooAdvanced() {
        let tooHard = ids(.hinge) { $0.minExperience != .beginner }
        assertDrops(SlotFiller.pool(.hinge, for: athlete(experience: .beginner)), tooHard, by: .experience)
    }

    func test_equipment_dropsWhatTheAthleteCannotLoad() {
        let owned = Equipment.allowedCoachDbSlugs([.dumbbells])
        let required = db.requiredEquipmentSlugs(forExerciseIds: ids(.squat))
        let unowned = ids(.squat) { !(required[$0.exerciseId] ?? []).isSubset(of: owned) }
        assertDrops(SlotFiller.pool(.squat, for: athlete(gear: [.dumbbells])), unowned, by: .equipment)
    }

    func test_recovery_dropsBlockedPrimeMovers() {
        let hamstrings = MuscleBucket.hamstrings.rawValue
        let loaded = ids(.hinge) {
            WorkoutGenerator.primaryMuscleBuckets(exerciseId: $0.exerciseId).contains(hamstrings)
        }
        assertDrops(SlotFiller.pool(.hinge, for: athlete(blocked: [hamstrings])), loaded, by: .recovery)
    }

    func test_alreadyUsed_dropsTheEarlierPick() throws {
        let first = try XCTUnwrap(SlotFiller.fill(slot(.core), for: athlete()).movement)
        assertDrops(SlotFiller.pool(.core, for: athlete(), excluding: [first.exerciseId]),
                    [first.exerciseId], by: .alreadyUsed)
    }

    // MARK: - Filters together

    /// A dumbbell owner with a hurt squat movement loses both sets, and a
    /// movement that fails both is reported as the injury.
    func test_injuryAndEquipment_together() throws {
        let owned = Equipment.allowedCoachDbSlugs([.dumbbells])
        let required = db.requiredEquipmentSlugs(forExerciseIds: ids(.squat))
        let usable = ids(.squat) { (required[$0.exerciseId] ?? []).isSubset(of: owned) }
        let unowned = ids(.squat).subtracting(usable)
        let hurtUsable = try XCTUnwrap(usable.min())
        let hurtUnowned = try XCTUnwrap(unowned.min())

        let pool = SlotFiller.pool(.squat, for: athlete(gear: [.dumbbells], injured: [hurtUsable, hurtUnowned]))
        func dropped(_ filter: SlotFiller.Filter) -> Set<Int> {
            Set(pool.dropped.filter { $0.filter == filter }.map(\.exerciseId))
        }
        XCTAssertEqual(dropped(.injury), [hurtUsable, hurtUnowned])
        XCTAssertEqual(dropped(.equipment), unowned.subtracting([hurtUnowned]))
        XCTAssertEqual(Set(pool.candidates.map(\.exerciseId)), usable.subtracting([hurtUsable]))
    }

    // MARK: - Empty slots

    func test_emptySlot_triesTemplateFallbacksThenCatalogDefaults() {
        let catalog = db.slotFallbacks(.hamstringIsolation)
        XCTAssertEqual(catalog, [.hinge, .glute])
        let hurt = ids(.hamstringIsolation).union(ids(.core)).union(ids(.hinge))
        let result = SlotFiller.fill(slot(.hamstringIsolation, .accessory, fallbacks: [.core]),
                                     for: athlete(injured: hurt))
        XCTAssertEqual(result.pools.map(\.kind), [.hamstringIsolation, .core, .hinge, .glute])
        XCTAssertEqual(result.movement?.kind, .glute)
    }

    func test_emptyOptionalSlot_isDroppedAndTheRestKeepsItsPlace() {
        let slots = [slot(.squat, .lead), slot(.calf, .accessory, position: 2, required: false),
                     slot(.core, .accessory, position: 3)]
        XCTAssertEqual(db.slotFallbacks(.calf), [])
        guard case .filled(let results) = SlotFiller.fill(template(slots), for: athlete(injured: ids(.calf)))
        else { return XCTFail("an optional slot failed the session") }
        XCTAssertEqual(results.map(\.slot), slots)
        XCTAssertEqual(results.map { $0.movement?.kind }, [.squat, nil, .core])
    }

    func test_emptyRequiredSlot_failsTheSessionAndSaysWhy() {
        let slots = [slot(.squat, .lead), slot(.calf, .accessory, position: 2), slot(.core, .accessory, position: 3)]
        guard case .failed(let result) = SlotFiller.fill(template(slots), for: athlete(injured: ids(.calf)))
        else { return XCTFail("a required slot was left empty") }
        XCTAssertEqual(result.slot, slots[1])
        XCTAssertNil(result.movement)
        XCTAssertEqual(Set(result.pools.flatMap(\.dropped).map(\.exerciseId)), ids(.calf))
        XCTAssertEqual(Set(result.pools.flatMap(\.dropped).map(\.filter)), [.injury])
    }

    // MARK: - Shipped templates

    func test_tier_ranksAndNeverDrops() throws {
        let lead = try XCTUnwrap(SlotFiller.fill(slot(.squat, .lead), for: athlete()).movement)
        XCTAssertTrue(SlotTier.lead.acceptedMovementTiers.contains(lead.tier))
        let home = try XCTUnwrap(SlotFiller.fill(
            slot(.squat, .lead), for: athlete(experience: .beginner, gear: [.bodyweight])).movement)
        XCTAssertEqual(home.kind, .squat)
        XCTAssertEqual(home.tier, .accessory)
    }

    /// Anyone with dumbbells, bands, a barbell or a gym gets every template,
    /// with no movement twice.
    func test_everyTemplateFills_withAnyLoadableEquipment() {
        let templates = db.sessionTemplates()
        XCTAssertFalse(templates.isEmpty)
        for gear in [[.dumbbells], [.bands], [.barbell], [.dumbbells, .bench], [.fullGym]] as [Set<Equipment>] {
            for experience in ExperienceLevel.allCases {
                for template in templates {
                    let label = "\(template.id) \(experience.rawValue) \(gear.map(\.rawValue).sorted())"
                    guard case .filled(let results) = SlotFiller.fill(
                        template, for: athlete(experience: experience, gear: gear))
                    else { XCTFail("\(label) did not fill"); continue }
                    XCTAssertEqual(results.map(\.slot), template.slots, label)
                    let picked = results.compactMap { $0.movement?.exerciseId }
                    XCTAssertEqual(Set(picked).count, picked.count, "\(label) repeats a movement")
                }
            }
        }
    }
}
