import XCTest
@testable import PhaseTraining

/// Program quality 2.3: the phase's training focus ranks authored routines.
final class FocusRoutineSelectionTests: XCTestCase {

    private let climbing = Sport.resolve(slug: "climbing")
    private let mtb = Sport.resolve(slug: "mountain-biking")

    private func goal(_ id: Int?) -> String? {
        id.flatMap { CoachDatabase.shared.routineGoal(id: $0) }
    }

    private func memory(_ sport: Sport, in phase: SeasonPhase) -> TrainingMemory {
        var m = TrainingMemory()
        m.primarySport = sport
        m.sports = [sport]
        m.seasonsBySport = [sport: phase]
        m.defaultSeason = phase
        m.experience = .intermediate
        m.equipment = [.fullGym]
        m.liftDaysPerWeek = 3
        return m
    }

    // MARK: - Size focus serves size work

    func test_sizeFocus_selectorServesHypertrophyInEveryPhase() {
        for slug in ["climbing", "mountain-biking", "alpine-skiing"] {
            for phase in SeasonPhase.allCases {
                for index in 0..<4 {
                    let id = AuthoredRoutineSelector.select(
                        sportSlug: slug, phase: phase, sessionIndex: index,
                        experience: .advanced, focus: .size)
                    XCTAssertEqual(goal(id), "hypertrophy", "\(slug) \(phase) #\(index): routine \(id.map(String.init) ?? "nil")")
                }
            }
        }
    }

    func test_sizeFocus_planServesHypertrophyRoutinesOnSportLiftDays() throws {
        for sport in [climbing, mtb] {
            var m = memory(sport, in: .offSeason)
            m.setFocus(.size, for: .offSeason)
            let plan = Planner.generate(memory: m, routines: [])
            let served = plan.days.filter { $0.kind == .lift && !$0.isComplementSession }
                .compactMap { $0.generatedWorkout?.authoredRoutineId }
            XCTAssertFalse(served.isEmpty, "\(sport.slug): no authored lift day")
            for id in served {
                XCTAssertEqual(goal(id), "hypertrophy", "\(sport.slug): routine \(id)")
            }
        }
    }

    func test_enduranceAndStrengthFocus_serveTheirGoals() {
        for phase in SeasonPhase.allCases {
            let e = AuthoredRoutineSelector.select(sportSlug: "mountain-biking", phase: phase,
                                                   sessionIndex: 0, experience: .advanced,
                                                   focus: .endurance)
            XCTAssertEqual(goal(e), "endurance", "\(phase)")
            let s = AuthoredRoutineSelector.select(sportSlug: "climbing", phase: phase,
                                                   sessionIndex: 0, experience: .advanced,
                                                   focus: .strength)
            XCTAssertTrue(["strength", "direct_strength", "power"].contains(goal(s) ?? ""),
                          "\(phase): \(goal(s) ?? "nil")")
        }
    }

    /// The focus never hands an athlete a routine above their level: an
    /// intermediate in pre-season has no general-fitness size routine at their
    /// level (589 and 590 are advanced), so the sport's own rotation serves.
    func test_focusRespectsDifficultyCeiling() {
        let difficulty = { (id: Int) in CoachDatabase.shared.routineDifficulty(forIds: [id])[id] }
        for index in 0..<6 {
            guard let id = AuthoredRoutineSelector.select(
                sportSlug: "mountain-biking", phase: .preSeason, sessionIndex: index,
                experience: .intermediate, focus: .size) else { continue }
            XCTAssertNotEqual(difficulty(id), "advanced", "routine \(id)")
        }
    }

    func test_unknownSlugWithFocus_stillReturnsNil() {
        XCTAssertNil(AuthoredRoutineSelector.select(sportSlug: "nonexistent-sport-xyz", phase: .offSeason,
                                                    sessionIndex: 0, focus: .size))
    }

    // MARK: - Sport focus is unchanged

    func test_sportFocus_selectorMatchesTheDefault() {
        for slug in ["climbing", "mountain-biking", "alpine-skiing", "snowboarding", "running"] {
            for phase in SeasonPhase.allCases {
                for index in 0..<5 {
                    for exp in [ExperienceLevel.beginner, .intermediate, .advanced] {
                        XCTAssertEqual(
                            AuthoredRoutineSelector.select(sportSlug: slug, phase: phase, sessionIndex: index,
                                                           experience: exp, sessionMinutes: 45,
                                                           focus: .sportPerformance),
                            AuthoredRoutineSelector.select(sportSlug: slug, phase: phase, sessionIndex: index,
                                                           experience: exp, sessionMinutes: 45),
                            "\(slug) \(phase) #\(index) \(exp)")
                    }
                }
            }
        }
    }

    /// A size focus on another phase leaves this week's plan as it was.
    func test_sportFocus_planEqualsTodaysForFixedSeed() {
        for sport in [climbing, mtb] {
            let base = memory(sport, in: .inSeason)
            var other = base
            other.setFocus(.size, for: .offSeason)
            let a = Planner.generate(memory: base, routines: [])
            let b = Planner.generate(memory: other, routines: [])
            XCTAssertEqual(a.days.map { $0.generatedWorkout?.exercises.map(\.exerciseId) },
                           b.days.map { $0.generatedWorkout?.exercises.map(\.exerciseId) },
                           sport.slug)
            XCTAssertEqual(a.days.map { $0.generatedWorkout?.authoredRoutineId },
                           b.days.map { $0.generatedWorkout?.authoredRoutineId }, sport.slug)
        }
    }

    // MARK: - availableFocuses

    func test_availableFocuses_fullGymOffersEveryFocus() {
        XCTAssertEqual(AuthoredRoutineSelector.availableFocuses(equipment: [], experience: nil),
                       TrainingGoal.allCases)
    }

    func test_availableFocuses_dropsSizeWhenNoSizeRoutineFitsTheEquipment() {
        let offered = AuthoredRoutineSelector.availableFocuses(equipment: ["hangboard"],
                                                               experience: .beginner)
        XCTAssertFalse(offered.contains(.size), "\(offered)")
        XCTAssertTrue(offered.contains(.sportPerformance))
    }
}
