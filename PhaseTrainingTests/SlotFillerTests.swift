import XCTest
@testable import PhaseTraining

/// The hard filters that decide which vetted movements a slot may use, and the
/// score that picks one of them.
final class SlotFillerTests: XCTestCase {

    private let db = CoachDatabase.shared

    /// An advanced lifter in a full gym with nothing to avoid, so a test that
    /// sets one limit sees the drops of one filter.
    private func athlete(experience: ExperienceLevel = .advanced, gear: Set<Equipment> = [.fullGym],
                         injured: Set<Int> = [], dislikes: [String] = [],
                         blocked: Set<String> = [], week: Int = 1, recent: Set<Int> = []) -> AthleteState {
        var state = AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: experience,
            season: .offSeason, availableEquipmentSlugs: Equipment.allowedCoachDbSlugs(gear),
            sessionsPerWeek: 3, targetObjectiveDate: nil, weekNumber: week, recentMovementIDs: recent,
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

    private func fill(_ slot: SessionTemplate.Slot, for athlete: AthleteState,
                      objective: TemplateObjective = .general) -> SlotFiller.SlotResult {
        SlotFiller.fill(SlotScore.Context(slot: slot, objective: objective, templateId: "test"), for: athlete)
    }

    private func name(_ movement: SlotMovement) throws -> String {
        try XCTUnwrap(db.exercise(id: movement.exerciseId)?.name)
    }

    private func results(_ template: SessionTemplate, _ athlete: AthleteState) throws -> [SlotFiller.SlotResult] {
        guard case .filled(let results) = SlotFiller.fill(template, for: athlete) else {
            return try XCTUnwrap(nil, "\(template.id) did not fill")
        }
        return results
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
        let first = try XCTUnwrap(fill(slot(.core), for: athlete()).movement)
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
        let result = fill(slot(.hamstringIsolation, .accessory, fallbacks: [.core]),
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

    /// A lumbar strain leaves no hamstring curl, and the slot's fallback had
    /// one hinge left: a sumo deadlift after the day's stiff-leg deadlift.
    func test_accessorySlot_fallsBackPastALeadHinge() throws {
        var memory = TrainingMemory()
        (memory.experience, memory.equipment) = (.intermediate, [.barbell, .dumbbells, .bench, .pullUpBar])
        memory.userInjuries = [UserInjury(slug: "lumbar-strain")]
        let lowerA = try XCTUnwrap(CoachDatabase.shared.sessionTemplate(id: "lower-a-strength"))
        let results = try results(lowerA, AthleteState.from(memory))
        XCTAssertEqual(results[1].movement?.kind, .hinge)
        XCTAssertEqual(results[3].slot.kind, .hamstringIsolation)
        XCTAssertEqual(results[3].movement?.kind, .glute)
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

    func test_requiredSlotAnInjuryEmpties_isDroppedWhileThreeMovementsStay() {
        let slots = [slot(.squat, .lead), slot(.calf, .accessory, position: 2), slot(.core, .accessory, position: 3),
                     slot(.biceps, .accessory, position: 4)]
        func outcome(_ athlete: AthleteState) -> SlotFiller.Outcome { SlotFiller.fill(template(slots), for: athlete) }
        guard case .filled(let results) = outcome(athlete(injured: ids(.calf)))
        else { return XCTFail("three movements were left and the session failed") }
        XCTAssertEqual(results.map(\.slot), slots)
        XCTAssertEqual(results.map { $0.movement?.kind }, [.squat, nil, .core, .biceps])

        // Another limit still fails the session, and so does soreness on the
        // one movement the injury left.
        var picky = athlete()
        picky.dislikedNameKeywords = ids(.calf).compactMap { db.exercise(id: $0)?.name.lowercased() }
        guard case .failed(let disliked) = outcome(picky) else { return XCTFail("a disliked slot was dropped") }
        XCTAssertEqual(disliked.slot, slots[1])
        let allButOne = ids(.calf).subtracting([ids(.calf).min() ?? 0])
        guard case .failed(let sore) = outcome(athlete(injured: allButOne, blocked: [MuscleBucket.calves.rawValue]))
        else { return XCTFail("a sore slot was dropped") }
        XCTAssertEqual(sore.slot, slots[1])
    }

    // MARK: - Score

    func test_sameInputs_giveTheSameSession() {
        for template in db.sessionTemplates() {
            XCTAssertEqual(SlotFiller.fill(template, for: athlete()),
                           SlotFiller.fill(template, for: athlete()), template.id)
        }
    }

    /// Weeks 1 to 3 with last week's picks recent and the legs sore in week 2:
    /// lead and main slots keep their movement in every template, and some
    /// accessory changes.
    func test_heldSlots_holdForWeeks1To3_andAccessoriesRotate() throws {
        var rotated = 0
        for template in db.sessionTemplates() {
            let first = try results(template, athlete(week: 1))
            var recent = Set(first.compactMap { $0.movement?.exerciseId })
            for week in 2...3 {
                var state = athlete(week: week, recent: recent)
                if week == 2 { state.easedBuckets = [MuscleBucket.quads.rawValue, MuscleBucket.hamstrings.rawValue] }
                let now = try results(template, state)
                for (was, filled) in zip(first, now) {
                    if SlotScore.isHeld(was.slot) {
                        XCTAssertEqual(filled.movement, was.movement, "\(template.id) \(was.slot.position) week \(week)")
                    } else if filled.movement != was.movement {
                        rotated += 1
                    }
                }
                recent.formUnion(now.compactMap { $0.movement?.exerciseId })
            }
        }
        XCTAssertGreaterThan(rotated, 0)
    }

    func test_heldSlot_changesInALaterBlock() {
        let picks = (0..<6).map { fill(slot(.squat, .lead), for: athlete(week: 1 + 4 * $0)).movement }
        XCTAssertGreaterThan(Set(picks.compactMap { $0?.exerciseId }).count, 1)
    }

    /// The seed alone moves the pick, with nothing recent to push it.
    func test_accessoryPick_movesWithTheWeekSeed() {
        let picks = (1...12).map { fill(slot(.biceps, .accessory), for: athlete(week: $0)).movement }
        XCTAssertGreaterThan(Set(picks.compactMap { $0?.exerciseId }).count, 1)
    }

    /// Every movement of every kind in turn: sunk or disliked, it is never
    /// picked while a neutral one is left, and sunk it still fills the slot
    /// when it is the only one.
    func test_sunkOrDisliked_neverBeatsNeutral() throws {
        for kind in SlotKind.allCases {
            let all = db.slotMovements(kind)
            XCTAssertGreaterThan(all.count, 1, kind.rawValue)
            for target in all {
                let label = try name(target)
                for tier in SlotTier.allCases {
                    var sunk = athlete()
                    sunk.exerciseAffinities = [label.lowercased(): AthleteState.affinitySinkThreshold]
                    XCTAssertNotEqual(fill(slot(kind, tier), for: sunk).movement?.exerciseId, target.exerciseId, label)
                    XCTAssertNotEqual(fill(slot(kind, tier), for: athlete(dislikes: [label])).movement?.exerciseId,
                                      target.exerciseId, label)
                    var alone = athlete(injured: ids(kind).subtracting([target.exerciseId]))
                    alone.exerciseAffinities = sunk.exerciseAffinities
                    XCTAssertEqual(fill(slot(kind, tier), for: alone).movement?.exerciseId, target.exerciseId, label)
                }
            }
        }
    }

    func test_weights_areTheSpecs() {
        XCTAssertEqual(SlotScore.Factor.allCases.map(\.weight), [30, 20, 20, 20, 10])
    }

    /// Each factor moves the points its own way, with the rest held equal.
    func test_points_perFactor() throws {
        func points(_ slug: String, _ kind: SlotKind, _ tier: SlotTier, _ athlete: AthleteState,
                    _ objective: TemplateObjective = .general) throws -> [SlotScore.Factor: Double] {
            let movement = try XCTUnwrap(db.slotMovements(kind).first { try name($0) == slug }, slug)
            let required = db.requiredEquipmentSlugs(forExerciseIds: [movement.exerciseId])[movement.exerciseId] ?? []
            return SlotScore.points(movement, required: required, in: SlotScore.Context(
                slot: slot(kind, tier), objective: objective, templateId: "test"), for: athlete)
        }
        let squat = "Barbell Back Squat", press = "Leg Press", air = "Squat (Bodyweight)"
        XCTAssertEqual(try points(squat, .squat, .lead, athlete(), .strength)[.objective], 30)
        XCTAssertEqual(try points(press, .squat, .lead, athlete(), .strength)[.objective], 22.5)
        XCTAssertEqual(try points(air, .squat, .lead, athlete(), .strength)[.objective], 0)
        XCTAssertEqual(try points(press, .squat, .main, athlete(), .size)[.objective], 30)
        XCTAssertEqual(try points("Goblet Squat", .squat, .main, athlete(), .size)[.objective], 22.5)

        XCTAssertEqual(try points(squat, .squat, .lead, athlete(experience: .beginner))[.experience], 10)
        XCTAssertEqual(try points(squat, .squat, .lead, athlete(experience: .intermediate))[.experience], 20)
        XCTAssertEqual(try points(press, .squat, .lead, athlete(experience: .advanced))[.experience], 10)

        var state = athlete(recent: ids(.squat))
        state.easedBuckets = [MuscleBucket.quads.rawValue]
        XCTAssertEqual(try points(air, .squat, .accessory, state)[.recovery], 0)
        XCTAssertEqual(try points(air, .squat, .accessory, state)[.variety], 0)
        XCTAssertEqual(try points(squat, .squat, .lead, state)[.recovery], 20)
        XCTAssertEqual(try points(squat, .squat, .lead, state)[.variety], 10)

        XCTAssertEqual(try points(squat, .squat, .lead, state)[.preference], 10)
        state.goalLiftNames = [squat.lowercased()]
        XCTAssertEqual(try points(squat, .squat, .lead, state)[.preference], 15)
        state.exerciseAffinities = [squat.lowercased(): 3, press.lowercased(): -1]
        XCTAssertEqual(try points(squat, .squat, .lead, state)[.preference], 20)
        XCTAssertEqual(try points(press, .squat, .lead, state)[.preference], 5)
    }

    func test_filledSlot_keepsItsKindAndTopFactor() throws {
        // Three curls, one liked: whenever the seed lands on it, that is why.
        let curls = Array(db.slotMovements(.biceps).prefix(3))
        let liked = try name(curls[0]).lowercased()
        var landed = 0
        for week in 1...12 {
            var state = athlete(injured: ids(.biceps).subtracting(curls.map(\.exerciseId)), week: week)
            state.exerciseAffinities = [liked: 2]
            let result = fill(slot(.biceps, .accessory), for: state)
            XCTAssertEqual(result.filledKind, .biceps)
            guard result.movement == curls[0] else { continue }
            landed += 1
            XCTAssertEqual(result.topFactor, .preference)
        }
        XCTAssertGreaterThan(landed, 0)
        let only = fill(slot(.hamstringIsolation, .accessory),
                        for: athlete(injured: ids(.hamstringIsolation)))
        XCTAssertEqual(only.filledKind, .hinge)
        XCTAssertNotNil(only.topFactor)
    }

    // MARK: - Shipped templates

    func test_tier_ranksAndNeverDrops() throws {
        let lead = try XCTUnwrap(fill(slot(.squat, .lead), for: athlete()).movement)
        XCTAssertTrue(SlotTier.lead.acceptedMovementTiers.contains(lead.tier))
        let home = try XCTUnwrap(fill(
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
