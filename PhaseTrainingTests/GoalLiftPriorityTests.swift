import XCTest
@testable import PhaseTraining

/// A user goal's lift ranks ahead of other movements serving the same demand
/// on complement days, and changes nothing anywhere else.
final class GoalLiftPriorityTests: XCTestCase {

    private let sports = ["alpine-skiing", "snowboarding", "running"]
    private let pressingFocuses: [ComplementFocus] = [.upperBody, .pushCore, .upperPush]
    private let weeks = 1...12

    private func memory(_ slug: String, _ phase: SeasonPhase, days: Int,
                        goals: [GoalTemplate] = []) throws -> TrainingMemory {
        var m = TrainingMemory()
        let sport = try XCTUnwrap(Sport.resolve(slug: slug))
        m.sports = [sport]; m.primarySport = sport
        m.seasonsBySport = [sport: phase]; m.defaultSeason = phase
        m.experience = .intermediate; m.equipment = [.fullGym]
        m.liftDaysPerWeek = days; m.sessionMinutes = 60
        m.onboardedAt = Date()
        m.userGoals = goals.map { UserGoal(templateId: $0, createdAt: Date(timeIntervalSince1970: 0)) }
        return m
    }

    private func athlete(_ m: TrainingMemory, _ slug: String, week: Int) -> AthleteState {
        AthleteState.from(m, variant: SportSeasonGenerator.defaultVariant(forSport: slug), weekNumber: week)
    }

    private func complementIds(_ a: AthleteState, _ focus: ComplementFocus) -> [Int] {
        SportSeasonGenerator.generateSession(
            a, sessionIndex: 0, complement: ComplementSlot(focus: focus, repeatNumber: 1)
        ).exercises.map(\.exerciseId)
    }

    // MARK: - Selection

    func test_benchGoal_raisesBenchShareOfComplementDays() throws {
        let bench = GoalTemplate.benchBodyweight.liftNames
        var withoutGoal = 0, withGoal = 0, sessions = 0, shorter = 0
        for slug in sports {
            for phase in SeasonPhase.allCases {
                let plain = try memory(slug, phase, days: 4)
                let goal = try memory(slug, phase, days: 4, goals: [.benchBodyweight])
                for week in weeks {
                    for focus in pressingFocuses {
                        let slot = ComplementSlot(focus: focus, repeatNumber: 1)
                        let a = SportSeasonGenerator.generateSession(
                            athlete(plain, slug, week: week), sessionIndex: 0, complement: slot)
                        let b = SportSeasonGenerator.generateSession(
                            athlete(goal, slug, week: week), sessionIndex: 0, complement: slot)
                        sessions += 1
                        if a.exercises.contains(where: { bench.contains($0.name.lowercased()) }) { withoutGoal += 1 }
                        if b.exercises.contains(where: { bench.contains($0.name.lowercased()) }) { withGoal += 1 }
                        // A goal lift with a higher fatigue cost can cost the session a
                        // movement to the phase's volume cap (`enforceFatigueCap`);
                        // never below the 3-movement floor.
                        if b.exercises.count < a.exercises.count { shorter += 1 }
                        XCTAssertGreaterThanOrEqual(b.exercises.count, min(3, a.exercises.count),
                                                    "\(slug) \(phase) w\(week) \(focus): \(b.exercises.map(\.name))")
                    }
                }
            }
        }
        print("GoalLiftPriority bench sessions: no goal \(withoutGoal), bench goal \(withGoal), of \(sessions); \(shorter) goal sessions one or more movements shorter")
        XCTAssertGreaterThan(withGoal, withoutGoal)
    }

    /// Complement days draw from `general-fitness`, which held only the
    /// dumbbell RDL among the deadlift goal's lifts until 2026-12-14
    /// (program-quality 2.7). A deadlift goal now reaches a barbell or trap
    /// bar deadlift on leg complement days, including for a general-fitness
    /// primary on its full-body (`legsPush`) day.
    func test_deadliftGoal_reachesBarbellDeadliftsOnLegComplementDays() throws {
        let deadlift = GoalTemplate.deadliftTwoXBodyweight.liftNames
        let barbell: Set<String> = ["trap bar deadlift", "romanian deadlift (barbell)"]
        var withoutGoal = 0, withGoal = 0, barbellWithGoal = 0, fullBodyBarbell = 0, sessions = 0
        for slug in ["general-fitness", "running", "alpine-skiing"] {
            for phase in SeasonPhase.allCases {
                let plain = try memory(slug, phase, days: 4)
                let goal = try memory(slug, phase, days: 4, goals: [.deadliftTwoXBodyweight])
                for week in weeks {
                    for focus: ComplementFocus in [.legs, .legsPush, .legsCore] {
                        let slot = ComplementSlot(focus: focus, repeatNumber: 1)
                        let a = SportSeasonGenerator.generateSession(
                            athlete(plain, slug, week: week), sessionIndex: 0, complement: slot)
                        let b = SportSeasonGenerator.generateSession(
                            athlete(goal, slug, week: week), sessionIndex: 0, complement: slot)
                        let names = b.exercises.map { $0.name.lowercased() }
                        sessions += 1
                        if a.exercises.contains(where: { deadlift.contains($0.name.lowercased()) }) { withoutGoal += 1 }
                        if names.contains(where: deadlift.contains) { withGoal += 1 }
                        if names.contains(where: barbell.contains) {
                            barbellWithGoal += 1
                            if slug == "general-fitness" && focus == .legsPush { fullBodyBarbell += 1 }
                        }
                    }
                }
            }
        }
        print("GoalLiftPriority deadlift sessions: no goal \(withoutGoal), deadlift goal \(withGoal) (barbell \(barbellWithGoal), general-fitness legsPush \(fullBodyBarbell)), of \(sessions)")
        XCTAssertGreaterThan(withGoal, withoutGoal)
        XCTAssertGreaterThan(barbellWithGoal, 0, "no leg complement day served a barbell or trap bar deadlift")
        XCTAssertGreaterThan(fullBodyBarbell, 0, "a general-fitness primary's full-body day never served a barbell deadlift")
    }

    func test_noGoal_leavesOutputUnchanged() throws {
        for slug in sports {
            for phase in SeasonPhase.allCases {
                let none = try memory(slug, phase, days: 4)
                let nonLift = try memory(slug, phase, days: 4, goals: [.fiveKUnder25, .climbsHundredPerMonth])
                let bench = try memory(slug, phase, days: 4, goals: [.benchBodyweight])
                for week in weeks {
                    let fromMemory = athlete(none, slug, week: week)
                    XCTAssertTrue(fromMemory.goalLiftNames.isEmpty)
                    var handBuilt = athlete(bench, slug, week: week)
                    handBuilt.goalLiftNames = []
                    let nonLiftState = athlete(nonLift, slug, week: week)
                    XCTAssertTrue(nonLiftState.goalLiftNames.isEmpty)
                    for focus in pressingFocuses {
                        let label = "\(slug) \(phase) w\(week) \(focus)"
                        let base = complementIds(fromMemory, focus)
                        XCTAssertEqual(complementIds(handBuilt, focus), base, label)
                        XCTAssertEqual(complementIds(nonLiftState, focus), base, label)
                    }
                    XCTAssertEqual(SportSeasonGenerator.generateWeek(handBuilt).map { $0.exercises.map(\.exerciseId) },
                                   SportSeasonGenerator.generateWeek(fromMemory).map { $0.exercises.map(\.exerciseId) },
                                   "\(slug) \(phase) w\(week)")
                }
            }
        }
    }

    /// Sport sessions (complement nil) are served as written: a goal leaves them alone.
    func test_benchGoal_leavesSportSessionsUnchanged() throws {
        for slug in sports {
            for phase in SeasonPhase.allCases {
                let none = try memory(slug, phase, days: 4)
                let bench = try memory(slug, phase, days: 4, goals: [.benchBodyweight])
                for week in weeks {
                    let goalState = athlete(bench, slug, week: week)
                    XCTAssertFalse(goalState.goalLiftNames.isEmpty)
                    XCTAssertEqual(SportSeasonGenerator.generateWeek(goalState).map { $0.exercises.map(\.exerciseId) },
                                   SportSeasonGenerator.generateWeek(athlete(none, slug, week: week)).map { $0.exercises.map(\.exerciseId) },
                                   "\(slug) \(phase) w\(week)")
                }
            }
        }
    }

    // MARK: - Adapter and catalog

    func test_goalLiftNames_unionOfGoalTemplates() throws {
        let m = try memory("alpine-skiing", .offSeason, days: 4,
                           goals: [.benchBodyweight, .pullUpUnweighted, .fiveKUnder25])
        XCTAssertEqual(athlete(m, "alpine-skiing", week: 1).goalLiftNames,
                       GoalTemplate.benchBodyweight.liftNames.union(GoalTemplate.pullUpUnweighted.liftNames))
        XCTAssertTrue(GoalTemplate.fiveKUnder25.liftNames.isEmpty)
        XCTAssertTrue(GoalTemplate.climbsHundredPerMonth.liftNames.isEmpty)
    }

    func test_goalLiftNames_existInCatalog() {
        let db = CoachDatabase.shared
        let slugs = db.sportMovementSportSlugs()
        XCTAssertFalse(slugs.isEmpty, "bundled coach.db has no sport_movements")
        let catalog = Set(slugs.flatMap { db.sportMovements(sport: $0) }.map { $0.name.lowercased() })
        for template in GoalTemplate.allCases {
            for name in template.liftNames {
                XCTAssertEqual(name, name.lowercased(), "\(template): \(name) must be lowercased")
                XCTAssertTrue(catalog.contains(name), "\(template): \(name) is not a sport_movements name")
            }
        }
    }
}
